"""Builds the ScanArena heroes: Blender -b --factory-startup -P build_heroes.py -- out.glb out.blend

Shapes use Godot axes (Y up, -Z forward) in the local space of the joint that carries them.
Vertex colour is sRGB. Alpha is gloss: 0-0.5 for fixed paint, 0.5-1 for paint tinted by the team.
"""

import math
import sys

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector
from mathutils.bvhtree import BVHTree

THIGH, SHIN, UPPER, FOREARM = 0.41, 0.4, 0.285, 0.285
TO_BLENDER = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
NAVY, INK, CREAM = "30383c", "131b23", "e7e4d7"
GOLD, CYAN, WHITE = "ffbd2e", "62f2ff", "ffffff"
MATTE, SATIN, GLOSS = 0.1, 0.5, 0.95
JOINTS = {
    "hips": (0, 0.84, 0), "chest": (0, 0.91, 0), "head": (0, 1.56, -0.012),
}


def rgb(code):
    return tuple(int(code[i:i + 2], 16) / 255 for i in (0, 2, 4))


def mix(a, b, t):
    t = max(0.0, min(1.0, t))
    return tuple(x + (y - x) * t for x, y in zip(a, b))


class Shape:
    def __init__(self, verts, faces):
        self.verts = [Vector(v) for v in verts]
        self.faces = faces

    def move(self, matrix):
        self.verts = [matrix @ v for v in self.verts]
        return self

    def warp(self, func):
        self.verts = [Vector(func(v)) for v in self.verts]
        return self

    def tree(self):
        return BVHTree.FromPolygons(self.verts, self.faces)


def join(shapes):
    verts, faces = [], []
    for shape in shapes:
        base = len(verts)
        verts += shape.verts
        faces += [tuple(i + base for i in face) for face in shape.faces]
    return Shape(verts, faces)


def place(pos, rot=(0, 0, 0)):
    return Matrix.Translation(pos) @ Euler(rot).to_matrix().to_4x4()


def skin(rows, start=None, end=None):
    count = len(rows[0])
    verts = [v for row in rows for v in row]
    faces = []
    for i in range(len(rows) - 1):
        for j in range(count):
            k = (j + 1) % count
            faces.append((i * count + j, (i + 1) * count + j, (i + 1) * count + k, i * count + k))
    for row, point, flip in ((0, start, False), (len(rows) - 1, end, True)):
        tip = len(verts)
        verts.append(point or sum(rows[row], Vector()) / count)
        for j in range(count):
            k = (j + 1) % count
            a, b = row * count + j, row * count + k
            faces.append((b, tip, a) if flip else (a, tip, b))
    shape = Shape(verts, faces)
    bm = bmesh.new()
    points = [bm.verts.new(v) for v in shape.verts]
    for face in faces:
        bm.faces.new([points[i] for i in face])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.verts.index_update()
    shape.faces = [tuple(v.index for v in face.verts) for face in bm.faces]
    bm.free()
    return shape


def curve(points, steps):
    points = [Vector(p) for p in points]
    out = []
    for i in range(len(points) - 1):
        a, b = points[max(i - 1, 0)], points[i]
        c, d = points[i + 1], points[min(i + 2, len(points) - 1)]
        for s in range(steps):
            t = s / steps
            out.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t
                              + (3 * b - a - 3 * c + d) * t ** 3))
    return out + [points[-1]]


def loft(rings, square=2.0, segs=16, steps=2):
    """Rings are (height, half width, half depth, depth offset)."""
    rows = []
    for ring in curve([Vector(r) for r in rings], steps):
        row = []
        for j in range(segs):
            a = j * math.tau / segs
            c, s = math.cos(a), math.sin(a)
            x = math.copysign(abs(c) ** (2 / square), c) * ring[1]
            z = math.copysign(abs(s) ** (2 / square), s) * ring[2]
            row.append(Vector((x, ring[0], z + ring[3])))
        rows.append(row)
    return skin(rows)


def ball(pos, size, rot=(0, 0, 0), segs=12, rings=7):
    rows = []
    for i in range(1, rings):
        p = math.pi * (i / rings - 0.5)
        rows.append([Vector((math.cos(j * math.tau / segs) * math.cos(p) * size[0] / 2,
                             math.sin(p) * size[1] / 2,
                             math.sin(j * math.tau / segs) * math.cos(p) * size[2] / 2))
                     for j in range(segs)])
    shape = skin(rows, Vector((0, -size[1] / 2, 0)), Vector((0, size[1] / 2, 0)))
    return shape.move(place(pos, rot))


def box(pos, size, radius=0.012, rot=(0, 0, 0), segments=None):
    segments = segments or (2 if sorted(size)[1] > 0.08 else 1)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1)
    bm.transform(Matrix.Diagonal((*size, 1)))
    bmesh.ops.bevel(bm, geom=bm.edges[:], offset=min(radius, min(size) * 0.46),
                    segments=segments, profile=0.5, affect="EDGES")
    bm.verts.index_update()
    shape = Shape([v.co.copy() for v in bm.verts],
                  [tuple(v.index for v in f.verts) for f in bm.faces])
    bm.free()
    return shape.move(place(pos, rot))


def tube(points, radii, normal=(0, 0, -1), flat=1.0, segs=8, steps=3):
    """Sweeps an ellipse; flat is its thickness along the normal relative to its width."""
    spine = curve([(*p, r) for p, r in zip(points, radii)], steps)
    rows = []
    for i, knot in enumerate(spine):
        along = (spine[min(i + 1, len(spine) - 1)] - spine[max(i - 1, 0)]).to_3d().normalized()
        up = Vector(normal)
        up = (up - along * up.dot(along)).normalized()
        side = along.cross(up)
        rows.append([knot.to_3d() + knot[3] * (side * math.cos(a) + up * math.sin(a) * flat)
                     for a in (j * math.tau / segs for j in range(segs))])
    ends = []
    for i, sign in ((0, -1), (-1, 1)):
        j = 1 if i == 0 else -2
        along = (spine[i].to_3d() - spine[j].to_3d()).normalized()
        ends.append(spine[i].to_3d() + along * spine[i][3] * 0.5)
    return skin(rows, *ends)


def disc(pos, radius, depth, rot=(math.pi / 2, 0, 0), segs=16):
    rim = depth * 0.3
    return loft([(-depth / 2, radius - rim, radius - rim, 0), (-depth / 2 + rim, radius, radius, 0),
                 (depth / 2 - rim, radius, radius, 0), (depth / 2, radius - rim, radius - rim, 0)],
                segs=segs, steps=1).move(place(pos, rot))


def fuse(shapes, voxel, tris, smooth=5):
    """Melts overlapping volumes into one sculpted surface."""
    source = join(shapes)
    mesh = bpy.data.meshes.new("fuse")
    mesh.from_pydata(source.verts, [], source.faces)
    obj = bpy.data.objects.new("fuse", mesh)
    bpy.context.collection.objects.link(obj)
    remesh = obj.modifiers.new("melt", "REMESH")
    remesh.mode = "VOXEL"
    remesh.voxel_size = voxel
    relax = obj.modifiers.new("relax", "SMOOTH")
    relax.factor = 0.5
    relax.iterations = smooth
    obj.modifiers.new("tri", "TRIANGULATE")
    bpy.context.view_layer.update()
    count = len(obj.evaluated_get(bpy.context.evaluated_depsgraph_get()).data.polygons)
    trim = obj.modifiers.new("trim", "DECIMATE")
    trim.ratio = min(1.0, tris / max(count, 1))
    bpy.context.view_layer.update()
    done = obj.evaluated_get(bpy.context.evaluated_depsgraph_get()).data
    shape = Shape([v.co.copy() for v in done.vertices], [tuple(p.vertices) for p in done.polygons])
    bpy.data.objects.remove(obj)
    bpy.data.meshes.remove(mesh)
    return shape


class Part:
    def __init__(self, name, at):
        self.name, self.at = name, Vector(at)
        self.verts, self.faces, self.paint = [], [], []
        self.smooth_skin = 0

    def add(self, shape, color, gloss=MATTE):
        """Colour is a hex code, a function of position, or a number: a shade of the team tint."""
        base = len(self.verts)
        for v in shape.verts:
            value = color(v) if callable(color) else color
            team = isinstance(value, (int, float))
            tone = (value,) * 3 if team else rgb(value) if isinstance(value, str) else value
            self.paint.append((*tone, gloss * 0.48 + (0.52 if team else 0)))
        self.verts += shape.verts
        self.faces += [tuple(i + base for i in f) for f in shape.faces]
        return shape

    def build(self, shade=True):
        mesh = bpy.data.meshes.new(self.name)
        mesh.from_pydata(self.verts, [], self.faces)
        mesh.update()
        mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))
        mesh.set_sharp_from_angle(angle=math.radians(76 if self.name.endswith("_head") else 48))
        light = [1.0] * len(self.verts)
        if shade:
            light = self.occlusion([v.normal.copy() for v in mesh.vertices])
            light[:self.smooth_skin] = [1.0] * self.smooth_skin
            hidden = [i for i, f in enumerate(self.faces) if all(light[v] <= 0 for v in f)]
        layer = mesh.color_attributes.new("Paint", "FLOAT_COLOR", "POINT")
        for i, tone in enumerate(self.paint):
            k = 0.52 + 0.48 * max(0.0, light[i])
            layer.data[i].color = (tone[0] * k, tone[1] * k, tone[2] * (k * 0.93 + 0.07), tone[3])
        mesh.color_attributes.active_color = layer
        if shade and hidden:
            bm = bmesh.new()
            bm.from_mesh(mesh)
            bm.faces.ensure_lookup_table()
            bmesh.ops.delete(bm, geom=[bm.faces[i] for i in hidden], context="FACES")
            bm.to_mesh(mesh)
            bm.free()
        mesh.transform(TO_BLENDER)
        obj = bpy.data.objects.new(self.name, mesh)
        obj.location = TO_BLENDER @ self.at
        bpy.context.collection.objects.link(obj)
        mesh.materials.append(PAINT)
        mesh.calc_loop_triangles()
        return len(mesh.loop_triangles)

    def occlusion(self, normals):
        tree = BVHTree.FromPolygons(self.verts, self.faces)
        out = []
        for v, n in zip(self.verts, normals):
            start, open_rays, weight = v + n * 0.0015, 0.0, 0.0
            hits = 0
            for ray in RAYS:
                facing = ray.dot(n)
                if facing < 0:
                    ray, facing = -ray, -facing
                found = tree.ray_cast(start, ray, 0.11)
                weight += facing
                if found[0] is None:
                    open_rays += facing
                else:
                    hits += 1
                    open_rays += facing * (found[3] / 0.11) ** 1.5 * 0.7
            # Every ray blocked means the point is buried in another volume.
            out.append(0.0 if hits == len(RAYS) else 0.02 + 0.98 * open_rays / weight)
        return out


class Surface:
    def __init__(self, shape):
        self.tree = shape.tree()

    def __call__(self, x, y, lift=0.0, back=False):
        ray = Vector((0, 0, -1 if back else 1))
        point, normal = self.tree.ray_cast(Vector((x, y, 1 if back else -1)), ray)[:2]
        if point is None:
            raise ValueError(f"nothing at {x}, {y}")
        if normal.dot(ray) > 0:
            normal = -normal
        return point + normal * lift

    def path(self, points, lift=0.0, back=False):
        return [self(x, y, lift, back) for x, y in points]


LOOKS = {
    1: {"skin": "b9683f", "hair": "27173f", "shine": "733e84", "iris": "2f8f6b", "pants": "242a37",
            "wide": 0.93, "jaw": 0.071, "brow": 0.0065},
    2: {"skin": "f2aa78", "hair": "6c371c", "shine": "c68e49", "iris": "2f73d8", "pants": "36373f",
            "wide": 1.0, "jaw": 0.092, "brow": 0.009},
    3: {"skin": "87492f", "hair": "22161c", "shine": "4d3138", "iris": "a5631f", "pants": "1e282c",
            "wide": 1.13, "jaw": 0.107, "brow": 0.012},
}


def head_base(slot):
    # Ring profiles control the silhouette. Sample more densely across the facial planes.
    jaw = LOOKS[slot]["jaw"]
    outline = [
        (-0.151, 0.025, 0.113, -0.069), (-0.140, jaw * 0.63, 0.128, -0.018),
        (-0.120, jaw, 0.132, 0.029), (-0.095, 0.063 + 0.5 * jaw, 0.133, 0.072),
        (-0.053, 0.121 if slot == 1 else 0.132, 0.134, 0.118),
        (-0.016, 0.135, 0.135, 0.143), (0.037, 0.134, 0.137, 0.151),
        (0.083, 0.135, 0.134, 0.143), (0.134, 0.112, 0.102, 0.118),
        (0.161, 0.064, 0.056, 0.083), (0.17, 0.025, 0.012, 0.047),
    ]
    rows = []
    # Concentrate samples at the nose tip without adding loops to the entire cranium.
    angles = [i * math.pi / 32 for i in range(-16, 17)]
    angles += [i * math.pi / 64 for i in range(-5, 6, 2)]
    angles += [i * math.pi / 12 for i in range(7, 18)]
    angles.sort()
    profiles = curve(outline, 8)
    for i, (y, w, front, back) in enumerate(profiles):
        if i % 2 and not -0.055 < y < -0.012:
            continue
        ring = []
        for a in angles:
            x = math.sin(a) * w
            arc = math.cos(a)
            z = (back - front) * 0.5 - (front + back) * 0.5 * arc
            if arc > 0:
                z -= facial_planes(abs(x), y, slot) * arc
            ring.append(Vector((x, y, z)))
        rows.append(ring)
    return skin(rows)


def soft(x, y, w, h):
    return math.exp(-((x / w) ** 2 + (y / h) ** 2))


def facial_planes(x, y, slot):
    depth = 0.014 * soft(x - 0.070, y + 0.034, 0.051, 0.035)
    depth += 0.007 * soft(x - 0.054, y - 0.037, 0.046, 0.018)
    depth -= 0.011 * soft(x - 0.054, y, 0.035, 0.024)
    depth += 0.01 * soft(x, y + 0.077, 0.051, 0.021)
    depth -= 0.004 * soft(x, y + 0.105, 0.04, 0.01)
    depth += 0.004 * soft(x, y + 0.122, 0.036, 0.016)
    depth -= 0.004 * soft(x - 0.044, y + 0.072, 0.014, 0.013)
    if slot == 2:
        depth += 0.004 * soft(x - 0.068, y + 0.024, 0.032, 0.023)
        depth -= 0.002 * soft(x, y + 0.086, 0.045, 0.011)
    scale = (0, 0.77, 0.91, 1.05)[slot]
    span = (0, 0.018, 0.021, 0.026)[slot]
    nose = 0.019 * soft(x, y + 0.01, span, 0.047)
    nose += 0.021 * math.exp(-((x / span) ** 2.4 + abs((y + 0.031) / 0.017) ** 3.1))
    nose += 0.012 * soft(x - span, y + 0.039, 0.012, 0.011)
    nose -= 0.005 * soft(x - span * 0.75, y + 0.045, 0.007, 0.005)
    return depth + scale * nose


def ribbon(left, right, bounds, point, steps=18, across=3):
    """An open patch following two contours on the front of the face."""
    verts, faces = [], []
    for i in range(steps + 1):
        x = left + (right - left) * i / steps
        lo, hi = bounds(x)
        for j in range(across + 1):
            index = len(verts)
            verts.append(point(x, lo + max(0.00005, hi - lo) * j / across))
            if i and j:
                k = index - across - 1
                quad = (k - 1, k, index, index - 1)
                faces.append(quad if left < right else quad[::-1])
    return Shape(verts, faces)


def make_eye(slot, side, look, at):
    x0 = side * 0.055
    y0 = -0.003 if slot != 3 else -0.009
    spot = at(x0, y0)
    eye = Part(f"s{slot}_eye{int(side > 0)}", Vector(JOINTS["head"]) + spot)
    width = (0, 0.036, 0.033, 0.032)[slot]
    height = (0, 0.019, 0.018, 0.0125)[slot]
    dark = "1c1426"

    def limits(x):
        t = (x - x0) / width * side
        fullness = max(0, 1 - t * t) ** 0.73
        mid = y0 + t * (0.004 if slot == 1 else 0.002)
        cheek = 0.003 if slot == 2 or (slot == 1 and side < 0) else 0
        slope = 0.31 if slot == 3 else 0.15
        return mid - (height * 0.88 - cheek) * fullness, mid + height * fullness * (1.0 + t * slope)

    def eye_point(x, y):
        p = (x - x0) / width
        curve_z = 0.007 * max(0, 1 - p * p - ((y - y0) / 0.034) ** 2)
        return at(x, y) - spot - Vector((0, 0, 0.002 + curve_z))

    def lash(x):
        t = (x - x0) / width * side
        top = limits(x)[1]
        weight = (0.003 if slot == 1 else 0.002) * (1.32 + t)
        return top - 0.42 * weight, top + 0.98 * weight

    def liner(x, y):
        return eye_point(x, y) - Vector((0, 0, 0.001))

    eye.add(ribbon(x0 - width, x0 + width, limits, eye_point, 28, 12), look["iris"])
    white_count = len(eye.verts)
    eye.add(ribbon(x0 - width, x0 + width, lash, liner, 28, 2), dark)
    wing = len(eye.verts)
    if slot == 1:
        tip = [liner(x0 + side * width * t, y0 + h) for t, h in
               [(0.67, 0.018), (0.92, 0.014), (1.27, 0.019)]]
        eye.add(tube(tip, [0.002, 0.0044, 0.0004], segs=6), dark)

    # Store the closed contour in UV so both lids can meet without flattening the pupil.
    closed = []
    for index, v in enumerate(eye.verts):
        x = v.x + x0
        lo, hi = limits(x)
        seam = lo * 0.67 + hi * 0.33
        offset = 0 if index < white_count else v.y + y0 - hi
        if index >= wing:
            offset = 0.35 * offset - 0.009 * max(0, abs(v.x) / width - 0.7)
        else:
            offset *= 0.72
        dest = eye_point(x, seam + offset)
        if index >= white_count:
            dest.z -= 0.001
        closed.append((dest.y, dest.z))
        alpha = 0.8 * (index % 13) / 12 if index < white_count else 1.0
        eye.paint[index] = (*eye.paint[index][:3], alpha)
    count = eye.build(False)
    mesh = bpy.data.objects[eye.name].data
    uv = mesh.uv_layers.new(name="Blink")
    for loop in mesh.loops:
        y, z = closed[loop.vertex_index]
        uv.data[loop.index].uv = (y, 1 - z)

    return count


def make_brow(part, slot, side, look, at, tense):
    def brow(x):
        u = (abs(x) - 0.019) / 0.081
        rise = (0.011 if slot == 1 else 0.008) * math.sin(u * math.pi * 0.89)
        base = (0, 0.026, 0.021, 0.015)[slot]
        if (side == -1 and slot == 1) or (side == 1 and slot == 2):
            base += 0.006
            rise += 0.004 * u
        if slot == 3:
            base += 0.012 * u - 0.004
        if tense:
            base = (0, 0.012, 0.009, 0.004)[slot] + u * 0.02
            rise *= 0.68
        end = max(0.01, min(1, u * 10)) ** 0.45
        thickness = look["brow"] * (1.0 - 0.96 * u ** 2) * end
        return base + rise - thickness, base + rise + thickness

    def arch(x, y):
        low, high = brow(x)
        roll = max(0, 1 - ((2 * y - low - high) / (high - low)) ** 2)
        return at(x, y, 0.0015 + roll * 0.0025)

    part.add(ribbon(side * 0.019, side * 0.1, brow, arch, 20, 4),
             look["hair"] if slot != 2 else "814323")


def make_mouth(part, slot, at, tense):
    size = (0, 0.038, 0.048, 0.036)[slot]
    gap = (0, 0.001, 0.011, 0.002)[slot]
    if tense:
        size *= 0.87
        gap = 0.0007

    def opening(x):
        t = x / size
        mid = -0.081 + (0, 0.006, 0.009, -0.001)[slot] * t ** 2 + (0, -0.006, 0.003, 0.003)[slot] * t
        if tense:
            mid = -0.083 - 0.005 * t ** 2
        return mid - gap * (1 - t * t), mid + 0.002 * (1 - t * t)

    def upper(x):
        hi = opening(x)[1]
        cupid = 0.007 - 0.0025 * math.exp(-(x / 0.009) ** 2)
        return hi, hi + cupid * (1 - (x / size) ** 2)

    def lower(x):
        lo = opening(x)[0]
        return lo - 0.008 * (1 - (x / size) ** 2), lo

    def lip(bounds):
        def project(x, y):
            low, high = bounds(x)
            roll = 1 - ((2 * y - low - high) / max(0.0001, high - low)) ** 2
            return at(x, y) - Vector((0, 0, 0.001 + max(0, roll) * 0.0027 * (1 - (x / size) ** 2)))
        return ribbon(-size, size, bounds, project, 28, 4)

    def tint(v):
        dark = rgb(("", "8e2343", "a34b39", "73343a")[slot])
        shine = rgb(("", "f56364", "ed8c6a", "c46858")[slot])
        return mix(dark, shine, 0.97 * soft(v.x, v.y + 0.091, 0.029, 0.006))

    part.add(lip(upper), tint, 0.24)
    part.add(lip(lower), tint, 0.36)
    part.add(ribbon(-size, size, opening, lambda x, y: at(x, y) - Vector((0, 0, 0.001)), 28, 5), "47182b")
    if slot == 2:
        def teeth(x):
            lo, hi = opening(x)
            if tense:
                mid = (hi + upper(x)[1]) * 0.5
                return mid, mid
            return hi - (hi - lo) * 0.70, hi - 0.001
        lift = 0.00145 if tense else 0.00185
        part.add(ribbon(-size * 0.85, size * 0.85, teeth,
                        lambda x, y: at(x, y) - Vector((0, 0, lift)), 28, 5),
                 lambda v: mix(rgb("fff6ed"), rgb("ae6763"), (abs(v.x) / size) ** 3))


def expression(slot, look, at):
    def pose(tense):
        part = Part(f"s{slot}_expression", JOINTS["head"])
        for side in (-1, 1):
            make_brow(part, slot, side, look, at, tense)
        make_mouth(part, slot, at, tense)
        return part

    rest = pose(False)
    count = rest.build(False)
    obj = bpy.data.objects[rest.name]
    obj.shape_key_add(name="Basis")
    key = obj.shape_key_add(name="Focus")
    for point, v in zip(key.data, pose(True).verts, strict=True):
        point.co = TO_BLENDER @ v
    return count


def goggles(part, slot):
    lens = Part(f"s{slot}_lens", JOINTS["head"])
    span = (0, 0.143, 0.145, 0.148)[slot]
    def limits(x):
        u = abs(x / span)
        bevel = max(0, (u - 0.84) / 0.16) ** 2
        bridge = math.exp(-((u / 0.177) ** 2))
        return -0.048 + 0.046 * bridge + 0.021 * u**3 + 0.018 * bevel, 0.057 - 0.013 * u**2 - 0.01 * bevel

    def dome(x, y):
        return Vector((x, y, -0.179 + 0.089 * (x / span)**2 + 2.6 * y**2))

    lens.add(ribbon(-span, span, limits, dome, 48, 8), "ffffff", GLOSS)
    for i in range(2):
        edge = [dome(x, limits(x)[i]) for x in [span * j / 20 for j in range(-20, 21)]]
        part.add(tube(edge, [0.0065 if i else 0.0045] * len(edge), steps=1), INK, SATIN)
        trim = [v + Vector((0, 0.004, -0.004)) for v in edge]
        if i:
            part.add(tube(trim, [0.0038] * len(edge), steps=1), 1.0 if slot != 2 else GOLD, GLOSS)
    for s in (-1, 1):
        part.add(tube([(s * span, 0.027, -0.09), (s * 0.154, 0.015, -0.052),
                       (s * 0.154, 0.012, 0.025), (s * 0.126, 0.008, 0.089)],
                      [0.023, 0.022, 0.019, 0.016], (s, 0, 0), 0.47), INK)
        part.add(box((s * span, 0.011, -0.091), (0.023, 0.049, 0.034), 0.008, (0, -s*0.52, 0)), 0.93, SATIN)
        part.add(ball((s*0.155, 0.011, -0.099), (0.008, 0.011, 0.011)), CREAM, GLOSS)
        axis = (0, 0, math.pi / 2)
        for x, radius, depth, color, gloss in [
                (0.153, 0.055, 0.032, INK, MATTE), (0.171, 0.051, 0.024, 0.91, SATIN),
                (0.184, 0.039, 0.009, NAVY, SATIN), (0.19, 0.028, 0.006, "596166", GLOSS)]:
            part.add(disc((s*x, -0.012, 0.004), radius, depth, axis, 24), color, gloss)
        for j in range(slot):
            part.add(box((s*0.194, -0.012, 0.004 + 0.012*(j - (slot-1)*0.5)),
                         (0.003, 0.027, 0.006), 0.001, (0.34, 0, 0)), CREAM, SATIN)
    part.add(tube([(0.174, -0.034, -0.02), (0.153, -0.064, -0.079), (0.103, -0.084, -0.128),
                   (0.063, -0.091, -0.151)], [0.006, 0.0045, 0.004, 0.005], (0, 1, 0)), INK, SATIN)
    part.add(box((0.059, -0.091, -0.151), (0.039, 0.019, 0.023), 0.008, (0, -0.32, 0)), NAVY)
    part.add(ball((0.065, -0.091, -0.162), (0.006, 0.005, 0.005)), CYAN, GLOSS)
    return lens.build(False)


def make_head(slot, look):
    part = Part(f"s{slot}_head", JOINTS["head"])
    tone = rgb(look["skin"])
    warm = mix(tone, rgb("f05443"), 0.40)

    def flesh(v):
        blush = soft(abs(v.x) - 0.072, v.y + 0.039, 0.039, 0.024)
        nose = soft(v.x, v.y + 0.035, 0.021, 0.017)
        socket = soft(abs(v.x) - 0.055, v.y - 0.005, 0.041, 0.029)
        skin_color = mix(tone, warm, blush + nose * 0.8)
        tip = soft(v.x, v.y + 0.027, 0.013, 0.008)
        shade = 0.28 * soft(v.x, v.y + 0.1, 0.027, 0.007)
        shade += 0.2 * soft(abs(v.x) - 0.043, v.y + 0.074, 0.01, 0.009)
        shade += (0.24 if slot == 3 else 0.12) * soft(v.x, v.y - 0.068, 0.17, 0.028)
        shade += 0.22 * soft(abs(v.x) - 0.077, v.y + 0.116, 0.077, 0.042)
        shade += 0.24 * soft(v.x, v.y + 0.048, 0.024, 0.006)
        cheek = 0.1 * soft(abs(v.x) - 0.086, v.y + 0.016, 0.036, 0.012)
        lit = mix(skin_color, rgb("552035"), 0.55 * socket + shade)
        return mix(lit, rgb("ffe4b4"), tip * 0.24 + cheek)

    at = Surface(part.add(head_base(slot), flesh, 0.19))
    part.smooth_skin = len(part.verts)
    def freckle(x, y, radius):
        def bounds(u):
            d = 0.86 * math.sqrt(max(0, radius ** 2 - (u - x) ** 2))
            return y - d, y + d
        mark = ribbon(x - radius, x + radius, bounds, lambda u, v: at(u, v, 0.00068), 6, 2)
        part.add(mark, "ac5235")

    count = 0
    for side in (-1, 1):
        count += make_eye(slot, side, look, at)
        ear = ball((side * 0.133, -0.015, 0), (0.048, 0.074, 0.043), (0.12, 0.45 * side, 0), 18, 10)
        for v in ear.verts:
            inset = soft(v.x * side - 0.151, v.y + 0.013, 0.012, 0.018)
            v.x -= side * inset * 0.010
            v.z += inset * 0.006
        part.add(ear, lambda v, side=side: mix(tone, warm, soft(v.x * side - 0.143, v.y + 0.012, 0.014, 0.02)))
        if slot == 1:
            part.add(ball((side * 0.138, -0.045, -0.01), (0.018, 0.018, 0.018)), GOLD, GLOSS)
        nostril = (0, 0.013, 0.016, 0.019)[slot]
        hole = at.path([(side * (nostril - 0.004), -0.047),
                        (side * nostril, -0.045), (side * (nostril + 0.004), -0.046)], 0.0006)
        part.add(tube(hole, [0.0004, 0.0013, 0.0004], segs=6), mix(tone, rgb("49172a"), 0.78))
        if slot == 2:
            for x, y, r in [(0.061, -0.026, 0.002), (0.075, -0.032, 0.0016), (0.051, -0.035, 0.0016)]:
                freckle(side * x, y, r * 1.11)
    count += goggles(part, slot)
    count += expression(slot, look, at)
    count += hair_for(part, slot, look, at)
    return count + part.build()


def lock(part, line, widths, base, shine, normal=(0, 0, -1), flat=0.69):
    # Vary the highlight along each strand so it follows the sweep even in shadow.
    segments = 14
    tuft = tube(line, widths, normal=normal, flat=flat, segs=segments, steps=4)
    first = len(part.paint)
    part.add(tuft, base, 0.38)
    for i in range(len(tuft.verts) - 2):
        along = (i // segments) / (4 * (len(line) - 1))
        theta = i * math.tau / segments
        streak = 0.5 + 0.5 * math.cos(theta * 4 + along * 1.1)
        gleam = soft(along - 0.53 - 0.14 * math.cos(theta), 0, 0.14, 1)
        value = 0.09 + streak * 0.27 + gleam * 0.43 + along * 0.18
        tone = mix(base, shine, value)
        if tuft.verts[i].z > 0.2:
            tone = mix(tone, rgb("179df4"), (along - 0.64) * 2.6)
        part.paint[first + i] = (*tone, 0.17)


def pony(part, base, shine, band, tilt):
    part.add(loft(band, segs=36, steps=1).move(tilt), 0.96, SATIN)
    stripe = [(y, 0.157, 0.168, 0.014) for y in (0.081, 0.085)]
    part.add(loft(stripe, segs=36, steps=1).move(tilt), 0.61)
    for s in (-1, 1):
        lock(part, [(s * 0.122, 0.089, -0.044), (s * 0.13, 0.044, -0.057),
                    (s * 0.131, -0.017, -0.085), (s * 0.112, -0.082, -0.101),
                    (s * 0.121, -0.104, -0.084)],
             [0.012, 0.021, 0.016, 0.007, 0.001], base, shine)
    lock(part, [(0.057, 0.16, -0.04), (0.027, 0.19, -0.096), (-0.052, 0.165, -0.122),
                (-0.107, 0.102, -0.113), (-0.141, 0.083, -0.104), (-0.166, 0.078, -0.094)],
         [0.023, 0.048, 0.047, 0.028, 0.011, 0.001], base, shine)
    lock(part, [(0.022, 0.162, -0.043), (0.067, 0.172, -0.094), (0.123, 0.128, -0.084),
                (0.155, 0.09, -0.035)], [0.034, 0.036, 0.023, 0.001], base, shine)
    lock(part, [(0.046, 0.183, -0.103), (0.013, 0.14, -0.15), (-0.042, 0.108, -0.154),
                (-0.08, 0.075, -0.141)], [0.012, 0.022, 0.016, 0.001], base, shine)
    part.add(ball((0, 0.201, 0.106), (0.127, 0.077, 0.127), (0.75, 0, 0), 20, 10), GOLD, 0.64)
    pivot = Vector((0, 0.20, 0.11))
    tail = Part("s1_tail", Vector(JOINTS["head"]) + pivot)
    for x, z, length in [(0, 0, 0.079), (-0.046, 0.022, 0.069), (0.052, 0.01, 0.095),
                         (0.012, 0.05, 0.111)]:
        lock(tail, [(0, 0.182, 0.098), (x * 0.62, 0.253 + z, 0.16),
                    (x, 0.235 + z, 0.255), (x * 1.23, 0.118, 0.27 + z),
                    (x * 1.7, -0.02, 0.247 + z), (x * 1.5, -length, 0.303 + z)],
             [0.024, 0.044, 0.056, 0.049, 0.029, 0.002], base, shine, normal=(1, 0, 0), flat=0.95)
    tail.verts = [v - pivot for v in tail.verts]
    return tail.build()


def hair_for(part, slot, look, at):
    base, shine = rgb(look["hair"]), rgb(look["shine"])

    def gleam(v):
        streak = 0.5 + 0.5 * math.sin(v.x * 95 + v.z * 38)
        return mix(base, shine, (v.y - 0.07) * 3.2 + streak * 0.13)

    crown = [ball((0, 0.09, 0.03), (0.296, 0.215, 0.286), segs=22, rings=12),
             ball((0, 0.0, 0.066), (0.274, 0.25, 0.194), segs=20, rings=12)]
    band = [(0.075, 0.145, 0.159, 0.014), (0.081, 0.156, 0.167, 0.014),
            (0.109, 0.156, 0.167, 0.014), (0.115, 0.143, 0.153, 0.014)]
    tilt = place((0, 0.0, 0), (0.1, 0, 0))
    if slot == 1:
        crown.append(ball((0, 0.13, -0.07), (0.21, 0.102, 0.126), segs=20))
        part.add(fuse(crown, 0.006, 900), gleam, 0.42)
        return pony(part, base, shine, band, tilt)
    elif slot == 2:
        crown.extend([
            ball((-0.012, 0.147, -0.034), (0.269, 0.159, 0.234), segs=22, rings=12),
            ball((0, 0.114, -0.084), (0.198, 0.102, 0.094), segs=18, rings=10),
        ])
        for s in (-1, 1):
            crown.append(tube([(s * 0.115, 0.079, -0.03), (s * 0.131, 0.035, -0.034),
                               (s * 0.13, -0.016, -0.04)], [0.032, 0.021, 0.008]))
        part.add(fuse(crown, 0.006, 940), lambda v: mix(rgb("843a1f"), rgb("ffb438"), (v.y - 0.028) * 5.4))
        # A swept crest with separate tapered locks keeps a single clear silhouette.
        crest = [
            ([(0.101, 0.115, -0.045), (0.057, 0.171, -0.083), (-0.028, 0.201, -0.117),
              (-0.111, 0.177, -0.099), (-0.158, 0.128, -0.049)], [0.028, 0.053, 0.054, 0.039, 0.002]),
            ([(0.093, 0.142, 0.034), (0.033, 0.193, -0.019), (-0.03, 0.224, -0.048),
              (-0.112, 0.228, -0.031), (-0.17, 0.197, 0.006)], [0.035, 0.06, 0.055, 0.032, 0.003]),
            ([(0.107, 0.104, 0.065), (0.047, 0.147, 0.01), (-0.065, 0.177, 0.032),
              (-0.156, 0.126, 0.124)], [0.04, 0.061, 0.049, 0.001]),
            ([(0.067, 0.182, -0.061), (0.123, 0.154, -0.032), (0.155, 0.092, 0.008)],
             [0.024, 0.035, 0.002]),
        ]
        crest.extend([
            ([(0.092, 0.161, -0.093), (0.032, 0.174, -0.144), (-0.056, 0.148, -0.158),
              (-0.121, 0.1, -0.106)], [0.016, 0.024, 0.022, 0.002]),
            ([(0.021, 0.22, -0.069), (-0.047, 0.248, -0.074), (-0.119, 0.26, -0.053),
              (-0.153, 0.26, 0.006)], [0.024, 0.027, 0.015, 0.001]),
        ])
        for line, weights in crest:
            lock(part, line, weights, base, shine, normal=(0, 1, 0), flat=0.9)
        part.add(loft([(h - 0.004, w * 0.99, d * 0.99, o) for h, w, d, o in band], segs=26, steps=1)
                 .move(tilt), 0.9)
    else:
        part.add(fuse([crown[1]], 0.008, 420), gleam)
        cap = loft([(0.062, 0.146, 0.151, 0.004), (0.1, 0.153, 0.157, 0.006),
                    (0.16, 0.143, 0.147, 0.012), (0.205, 0.106, 0.11, 0.016),
                    (0.228, 0.05, 0.052, 0.018)], segs=26)
        part.add(cap, lambda v: 0.98 if v.z < 0.035 else 0.68, 0.25)
        part.add(loft([(0.058, 0.148, 0.153, 0.004), (0.064, 0.156, 0.161, 0.004),
                       (0.085, 0.157, 0.162, 0.004), (0.091, 0.149, 0.154, 0.004)],
                      segs=26, steps=1), INK, SATIN)

        def arc(v):
            return (v.x, v.y - v.x * v.x * 1.6 - max(0, -v.z - 0.15) * 0.14, v.z + v.x * v.x * 2.4)

        brim = box((0, 0.105, -0.17), (0.25, 0.02, 0.174), 0.009)
        bm = bmesh.new()
        mesh = bpy.data.meshes.new("brim")
        mesh.from_pydata(brim.verts, [], brim.faces)
        bm.from_mesh(mesh)
        bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=3, use_grid_fill=True)
        bm.verts.index_update()
        brim = Shape([v.co.copy() for v in bm.verts], [tuple(v.index for v in f.verts) for f in bm.faces])
        bm.free()
        part.add(brim.warp(arc), lambda v: 0.82 if v.y > 0.07 else 0.5, SATIN)
        part.add(ball((0, 0.236, 0.018), (0.034, 0.018, 0.034)), CREAM)
        front = Surface(cap)
        spot = front(0, 0.146, 0.0)
        part.add(disc(spot, 0.034, 0.014, (math.pi / 2 + 0.35, 0, 0)), CREAM, SATIN)
        part.add(disc(spot + Vector((0, 0.002, -0.007)), 0.02, 0.012, (math.pi / 2 + 0.35, 0, 0)),
                 GOLD, GLOSS)
        for side in (-1, 1):
            seam = [front(x * side, y, 0.001) for x, y in
                    [(0.092, 0.106), (0.088, 0.141), (0.067, 0.185), (0.026, 0.223)]]
            part.add(tube(seam, [0.0014] * 4, segs=6), 0.77)
        beard = [tube([(s * 0.132, 0.018, -0.012), (s * 0.126, -0.06, -0.04),
                       (s * 0.082, -0.128, -0.084), (0, -0.145, -0.104)],
                      [0.02, 0.031, 0.043, 0.05]) for s in (-1, 1)]
        for x, drop, r in ((0, -0.192, 0.045), (-0.05, -0.177, 0.038), (0.05, -0.177, 0.038)):
            beard.append(tube([(x, -0.125, -0.1), (x * 0.95, -0.153, -0.116),
                               (x * 0.7, drop, -0.118)], [r, r, 0.011]))
        beard.append(ball((0, -0.14, -0.089), (0.211, 0.097, 0.127), segs=18, rings=10))
        for side in (-1, 1):
            beard.append(tube([(0.035 * side, -0.118, -0.116), (0.066 * side, -0.109, -0.103),
                               (0.097 * side, -0.082, -0.08), (0.126 * side, -0.043, -0.047)],
                              [0.011, 0.025, 0.032, 0.017]))
        beard.append(ball((0, -0.114, -0.135), (0.054, 0.033, 0.026)))
        beard += [tube(at.path([(0, -0.059), (s * 0.03, -0.061), (s * 0.065, -0.078)], 0.003),
                       [0.01, 0.0125, 0.003]) for s in (-1, 1)]
        part.add(fuse(beard, 0.0045, 1760, 9),
                 lambda v: mix(base, shine, 0.29 + 0.14 * math.sin(v.x * 200 + v.y * 17) - (v.y + 0.13) * 2))
    return 0


def make_chest(slot, look):
    part = Part(f"s{slot}_chest", JOINTS["chest"])
    w = look["wide"]
    waist = 0.86 if slot == 1 else 1.0
    torso = loft([(0.0, 0.156 * w * waist, 0.118 * w, 0), (0.12, 0.158 * w * waist, 0.12 * w, 0),
                  (0.27, 0.205 * w, 0.146 * w, 0), (0.38, 0.216 * w, 0.14 * w, 0.006),
                  (0.45, 0.155, 0.105, 0.01), (0.49, 0.08, 0.075, 0.008)], 2.5, 24)
    front = Surface(torso)
    crop = 0.13 if slot == 1 else -1
    part.add(torso, lambda v: look["pants"] if v.y < crop else 0.98, 0.2)
    part.add(loft([(0.41, 0.062, 0.064, 0), (0.5, 0.057, 0.059, 0), (0.575, 0.06, 0.062, -0.006)]),
             mix(rgb(look["skin"]), rgb("501d30"), 0.34), 0.16)
    sides = (-1, 1)
    for s in sides:
        for dx, color in [(0, NAVY), (0.007, CREAM)]:
            piping = front.path([(s*(0.110*w*waist+dx), 0.05), (s*(0.126*w*waist+dx), 0.138),
                                 (s*(0.165*w+dx), 0.27), (s*(0.173*w+dx), 0.37)], 0.003)
            part.add(tube(piping, [0.004 if not dx else 0.002]*4, flat=0.6, segs=6),color)
    # Belt
    part.add(loft([(-0.022, 0.158 * w * waist, 0.121 * w, 0), (-0.014, 0.167 * w * waist, 0.13 * w, 0),
                   (0.026, 0.167 * w * waist, 0.13 * w, 0), (0.034, 0.158 * w * waist, 0.121 * w, 0)],
                  2.5, 24, 1), INK, SATIN)
    part.add(box((0, 0.006, -0.131 * w), (0.064, 0.05, 0.022), 0.008), GOLD, GLOSS)
    if slot == 1:
        part.add(loft([(0.115, 0.158, 0.13, 0), (0.123, 0.17, 0.142, 0), (0.158, 0.174, 0.145, 0),
                       (0.166, 0.164, 0.134, 0)], 2.5, 24, 1), CREAM)
        for s in sides:
            part.add(tube([(s * 0.012, 0.445, -0.112), (s * 0.075, 0.5, -0.075),
                           (s * 0.092, 0.525, 0.012), (0, 0.528, 0.09)],
                          [0.02, 0.034, 0.037, 0.037], (s, 0.2, 0), 0.5), 0.8)
            part.add(tube(front.path([(s * 0.165, 0.33), (s * 0.095, 0.27), (s * 0.024, 0.255)], 0.002),
                          [0.012, 0.014, 0.012], flat=0.6), CREAM)
        part.add(tube(front.path([(0, 0.165), (0, 0.28), (0, 0.42)], 0.002), [0.009] * 3, flat=0.8),
                 INK, SATIN)
        part.add(box(front(0, 0.375, 0.012), (0.018, 0.032, 0.012), 0.004), GOLD, GLOSS)
    elif slot == 2:
        hood = [tube([(s * 0.03, 0.43, -0.115), (s * 0.105, 0.478, -0.055), (s * 0.125, 0.51, 0.045),
                      (0, 0.5, 0.135)], [0.026, 0.038, 0.048, 0.058], (0, 1, 0), 0.85)
                for s in sides]
        part.add(fuse(hood + [ball((0, 0.44, 0.13), (0.2, 0.14, 0.09))], 0.009, 650), 0.76)
        for s in sides:
            string = front.path([(s * 0.035, 0.42), (s * 0.04, 0.36), (s * 0.036, 0.31)], 0.006)
            part.add(tube(string, [0.0065] * 3, segs=6), CREAM)
            part.add(ball(string[-1], (0.018, 0.026, 0.018), segs=8, rings=6), GOLD, GLOSS)
        pocket = box((0, 0.115, -0.123), (0.2, 0.105, 0.036), 0.016)
        part.add(pocket.warp(lambda v: (v.x * (1.15 - (v.y - 0.06) * 3), v.y, v.z)), 0.72)
        part.add(tube(front.path([(-0.17, 0.4), (-0.06, 0.29), (0.07, 0.185), (0.15, 0.13)], 0.006),
                      [0.022] * 4, flat=0.4), INK, SATIN)
        part.add(box(front(-0.06, 0.29, 0.016), (0.052, 0.046, 0.022), 0.007, (0, 0, -0.75)), GOLD,
                 SATIN)
    else:
        plate = loft([(0.13, 0.168, 0.137, 0), (0.145, 0.183, 0.156, 0), (0.26, 0.217, 0.18, 0),
                      (0.355, 0.2, 0.172, 0.003), (0.38, 0.17, 0.15, 0.004)], 2.9, 24, 2)
        part.add(plate, INK, SATIN)
        over = Surface(plate)
        for s in sides:
            pad = box((s * 0.082, 0.29, over(s * 0.082, 0.29).z), (0.132, 0.1, 0.035), 0.014,
                      (-0.06, -s * 0.14, s * 0.1))
            part.add(pad, 0.96, SATIN)
            part.add(box((s * 0.092, 0.19, over(s * 0.092, 0.19).z - 0.006), (0.082, 0.066, 0.045),
                         0.013, (0, -s * 0.12, 0)), "39464a")
            part.add(tube([(s * 0.12, 0.35, -0.152), (s * 0.128, 0.445, -0.09), (s * 0.125, 0.455, 0.05),
                           (s * 0.12, 0.35, 0.152)], [0.029] * 4, (0, 1, 0), 0.5), INK, SATIN)
            part.add(box((s * 0.158, 0.0, -0.095), (0.062, 0.078, 0.05), 0.013, (0, -s * 0.75, 0)),
                     "39464a")
        part.add(box((0, 0.24, over(0, 0.24).z - 0.006), (0.016, 0.16, 0.016), 0.005), GOLD, GLOSS)
        part.add(loft([(0.43, 0.115, 0.1, 0.01), (0.475, 0.1, 0.092, 0.012), (0.52, 0.083, 0.08, 0.012),
                       (0.528, 0.074, 0.072, 0.012)]), 0.72)
    for side in sides:
        x = side * 0.113 * w * waist
        buckle = (0, -side * 0.39, 0)
        base = Vector((x, 0.02, -0.109 * w))
        part.add(box(base, (0.074, 0.107, 0.048), 0.01, buckle), NAVY)
        part.add(box(base+Vector((side*0.007, 0.02, -0.02)), (0.075, 0.034, 0.02), 0.006, buckle), INK)
        part.add(box(base+Vector((side*0.012, 0.008, -0.029)), (0.014, 0.025, 0.008), 0.002, buckle), GOLD, GLOSS)
    for j in range(6):
        y = 0.179 + j*0.023
        if slot == 1:
            part.add(box(front(0, y, 0.012), (0.011, 0.006, 0.006), 0.002), "a0a6a2", GLOSS)
    back = front(0, 0.26, 0, True).z + (0.035 if slot == 3 else 0.0)
    part.add(box((0, 0.265, back + 0.022), (0.2 * w, 0.225, 0.075), 0.024, (0, 0, 0), 3), INK, SATIN)
    part.add(box((0, 0.3, back + 0.053), (0.158 * w, 0.125, 0.034), 0.014), 0.96, SATIN)
    part.add(disc((0, 0.302, back + 0.072), 0.048, 0.016), CREAM, SATIN)
    part.add(disc((0, 0.302, back + 0.08), 0.028, 0.014), GOLD, GLOSS)
    for x in (-0.048, 0, 0.048):
        part.add(box((x, 0.193, back + 0.056), (0.03, 0.036, 0.018), 0.007), CYAN, GLOSS)
    if slot != 3:
        for s in sides:
            part.add(tube([(s * 0.1, 0.335, back + 0.01), (s * 0.118, 0.45, 0.07),
                           (s * 0.12, 0.452, -0.055), front(s * 0.128, 0.36, 0.004),
                           front(s * 0.15 * w, 0.24, 0.004)], [0.021] * 5,
                          (0, 0.7, -0.7), 0.45), INK, SATIN)
    return part.build()


def make_hips(slot, look):
    part = Part(f"s{slot}_hips", JOINTS["hips"])
    w = look["wide"]
    part.add(loft([(-0.115, 0.1, 0.09, 0), (-0.05, 0.172 * w, 0.132 * w, 0.006),
                   (0.045, 0.16 * w, 0.122 * w, 0), (0.09, 0.146 * w, 0.112 * w, 0)], 2.4, 20),
             look["pants"])
    if slot == 1:
        # Jacket sleeves tied at the hip would hide the legs; a small side pouch keeps them clear.
        part.add(box((0.166, -0.015, 0.0), (0.046, 0.096, 0.1), 0.016), 0.84, SATIN)
        part.add(box((0.188, 0.008, 0.0), (0.014, 0.03, 0.03), 0.005), GOLD, GLOSS)
    return part.build()


def make_leg(slot, look, i):
    side = 2 * i - 1
    w = look["wide"]
    pants = rgb(look["pants"])
    root = Vector(JOINTS["hips"]) + Vector((side * 0.09, -0.02, 0))
    baggy = {1: 0.0, 2: 0.011, 3: 0.006}[slot]
    leg = Part(f"s{slot}_leg{i}", root)
    leg.add(loft([(-THIGH - 0.035, 0.05, 0.055, 0), (-THIGH + 0.05, 0.073 * w + baggy, 0.08 * w + baggy, 0),
                  (-0.17, 0.099 * w + baggy, 0.112 * w + baggy, 0), (0.0, 0.103 * w, 0.12 * w, 0),
                  (0.05, 0.056, 0.068, 0)], 2.2), look["pants"])
    out = side * 0.098 * w
    if slot == 1:
        leg.add(tube([(side * 0.09, -0.03, 0), (side * 0.096, -0.17, 0), (side * 0.071, -0.33, 0)],
                     [0.021, 0.021, 0.017], (side, 0, 0), 0.4), 0.95)
    else:
        leg.add(box((out, -0.2, 0.004), (0.046, 0.13, 0.125), 0.016, (0, 0, side * 0.1)),
                mix(pants, (1, 1, 1), 0.12))
        leg.add(box((out + side * 0.018, -0.152, 0.004), (0.026, 0.04, 0.134), 0.01), 0.9)
        leg.add(box((out+side*0.026, -0.206, 0.005), (0.012, 0.079, 0.024), 0.004), NAVY)
        leg.add(box((out+side*0.034, -0.183, 0.005), (0.008, 0.024, 0.031), 0.003), GOLD, GLOSS)
    for v in leg.verts:
        fold = math.sin(v.y*103 + v.x*19 + v.z*8) * soft(0, v.y+0.295, 1, 0.056)
        v.z *= 1 + 0.048*fold
    count = leg.build()
    knee = Part(f"s{slot}_knee{i}", root - Vector((0, THIGH, 0)))
    knee.add(loft([(-SHIN + 0.03, 0.052, 0.057, 0.004), (-0.27, 0.063 * w + baggy, 0.069 * w + baggy, 0.01),
                   (-0.13, 0.078 * w + baggy, 0.089 * w + baggy, 0.016), (0.0, 0.072 * w, 0.076 * w, 0),
                   (0.048, 0.04, 0.043, 0)], 2.2), mix(pants, (1, 1, 1), 0.04))
    big = 1.14 if slot == 3 else 1.0
    knee.add(loft([(-0.035, 0.079 * w + baggy * 0.7, 0.085 * w + baggy * 0.7, 0.002),
                   (0.012, 0.079 * w + baggy * 0.5, 0.083 * w + baggy * 0.5, 0)], steps=1), INK, SATIN)
    knee.add(box((0, -0.012, -0.064 * w - baggy * 0.6), (0.122 * big, 0.142 * big, 0.058), 0.024,
                 (0.06, 0, 0), 3), 0.95, SATIN)
    knee.add(box((0, -0.012, -0.093 * w - baggy * 0.6), (0.062 * big, 0.03, 0.014), 0.006), CREAM, SATIN)
    if slot == 3:
        knee.add(box((0, -0.185, -0.07), (0.098, 0.15, 0.036), 0.015, (-0.07, 0, 0)), 0.82, SATIN)
    if slot != 1:
        knee.add(loft([(-0.325, 0.058, 0.064, 0.004), (-0.316, 0.08, 0.086, 0.005),
                       (-0.285, 0.08, 0.086, 0.006), (-0.275, 0.06, 0.066, 0.007)], steps=1), INK)
    count += knee.build()
    return count + make_foot(slot, look, i, root - Vector((0, THIGH + SHIN, 0)))


def make_foot(slot, look, i, at):
    part = Part(f"s{slot}_foot{i}", at)
    big = 1.08 if slot == 3 else 0.96 if slot == 1 else 1.02
    lay = place((0, 0, 0), (-math.pi / 2, 0, 0))

    def wide(rings, square):
        return loft([(h, x * big, y, z) for h, x, y, z in rings], square, 20).move(lay)

    upper = fuse([
        wide([(-0.095, 0.046, 0.032, -0.02), (-0.05, 0.066, 0.046, -0.02), (0.05, 0.07, 0.044, -0.024),
              (0.14, 0.071, 0.037, -0.03), (0.195, 0.046, 0.022, -0.04)], 2.4),
        loft([(-0.04, 0.066 * big, 0.074, 0.012), (0.035, 0.062, 0.068, 0.01), (0.1, 0.064, 0.07, 0.01)]),
    ], 0.008, 460)
    part.add(upper, 0.97, SATIN)
    part.add(wide([(-0.112, 0.05, 0.017, -0.058), (-0.075, 0.069, 0.02, -0.057), (0.05, 0.073, 0.018, -0.058),
                   (0.15, 0.075, 0.018, -0.056), (0.214, 0.046, 0.017, -0.05)], 2.6), CREAM, 0.3)
    part.add(wide([(-0.105, 0.052, 0.005, -0.072), (0.06, 0.074, 0.005, -0.0715), (0.205, 0.046, 0.005, -0.07)],
                  2.6), INK)
    part.add(ball((0, -0.03, -0.166), (0.134 * big, 0.064, 0.088)), CREAM, 0.4)
    part.add(box((0, 0.065, -0.068), (0.068, 0.125, 0.034), 0.014, (0.2, 0, 0)), INK, SATIN)
    for n in range(3):
        y, z = 0.012 + n * 0.031, -0.108 + n * 0.0135
        part.add(box((0, y, z), (0.082, 0.013, 0.021), 0.005, (0.75 - n * 0.28, 0, 0)), WHITE)
    part.add(loft([(0.078, 0.062, 0.068, 0.01), (0.085, 0.072, 0.078, 0.01), (0.106, 0.072, 0.078, 0.01),
                   (0.113, 0.062, 0.068, 0.01)], steps=1), INK)
    side = 2 * i - 1
    part.add(tube([(side * 0.066 * big, -0.03, 0.05), (side * 0.071 * big, -0.012, -0.02),
                   (side * 0.069 * big, -0.03, -0.085)], [0.012, 0.014, 0.005], (side, 0, 0), 0.5),
             GOLD if slot == 3 else CREAM, SATIN)
    return part.build()


def make_arm(slot, look, i):
    # A posed arm turns its local -Z toward the outside of the elbow.
    side = 2 * i - 1
    w = look["wide"]
    root = Vector(JOINTS["chest"]) + Vector((side * 0.212, 0.4, 0.008))
    arm = Part(f"s{slot}_arm{i}", root)
    puff = {1: 0.004, 2: 0.007, 3: 0.004}[slot]
    sleeve = [(-0.17, 0.059 * w + puff, 0.063 * w + puff, 0), (-0.1, 0.067 * w + puff, 0.072 * w + puff, 0),
              (-0.01, 0.075 * w, 0.08 * w, 0), (0.045, 0.057, 0.063, 0), (0.07, 0.025, 0.028, 0)]
    lower = [(-UPPER - 0.03, 0.042, 0.045, 0), (-0.2, 0.053 * w, 0.057 * w, 0)]
    if slot == 2:
        arm.add(loft(lower + sleeve), 0.98, 0.2)
    else:
        arm.add(loft(sleeve), 0.98, 0.2)
        arm.add(loft(lower + [(-0.15, 0.056 * w, 0.06 * w, 0)]), look["skin"], 0.3)
    # Rubber shoulder patch with the same bars as the headset.
    height = -0.091 if slot == 3 else -0.052
    z = -0.077*w - puff
    arm.add(box((0, height, z), (0.078, 0.069, 0.016), 0.007), INK, SATIN)
    arm.add(box((0, height, z-0.008), (0.065, 0.056, 0.006), 0.003), "37434c")
    for j in range(slot):
        arm.add(box(((j-(slot-1)*0.5)*0.016, height, z-0.012), (0.009, 0.035, 0.004),
                    0.001, (0, 0, 0.32)), CREAM, SATIN)
    if slot == 1:
        for y in (-0.122, -0.165):
            arm.add(loft([(y - 0.016, 0.06, 0.064, 0), (y - 0.012, 0.07, 0.074, 0),
                          (y + 0.009, 0.072, 0.077, 0), (y + 0.013, 0.063, 0.067, 0)], steps=1), CREAM)
    elif slot == 2:
        arm.add(loft([(-0.205, 0.062, 0.066, 0), (-0.198, 0.071, 0.075, 0), (-0.165, 0.075, 0.08, 0),
                      (-0.157, 0.066, 0.07, 0)], steps=1), CREAM)
    else:
        arm.add(loft([(-0.188, 0.064, 0.069, 0), (-0.18, 0.076, 0.081, 0), (-0.15, 0.079, 0.084, 0),
                      (-0.142, 0.07, 0.074, 0)], steps=1), 0.66)
        shell = ball((0, 0.0, -0.012), (0.2, 0.165, 0.2), segs=20, rings=10)
        arm.add(shell.warp(lambda v: (v.x, max(v.y, -0.04), v.z)), 0.92, SATIN)
        arm.add(loft([(-0.05, 0.096, 0.096, -0.012), (-0.044, 0.105, 0.105, -0.012),
                      (-0.026, 0.105, 0.105, -0.012), (-0.02, 0.096, 0.096, -0.012)],
                     segs=22, steps=1), GOLD, GLOSS)
    count = arm.build()
    elbow = Part(f"s{slot}_elbow{i}", root - Vector((0, UPPER, 0)))
    elbow.add(loft([(-FOREARM, 0.034, 0.036, 0), (-0.11, 0.053 * w, 0.056 * w, 0), (0.0, 0.049 * w, 0.051 * w, 0),
                    (0.04, 0.028, 0.03, 0)]), 0.9 if slot == 2 else look["skin"], 0.3)
    elbow.add(ball((0, 0, 0), (0.126*w, 0.133, 0.136*w), segs=16, rings=9), NAVY)
    elbow.add(loft([(-0.066, 0.055*w, 0.06*w, 0), (-0.06, 0.062*w, 0.066*w, 0),
                    (-0.039, 0.064*w, 0.068*w, 0), (-0.033, 0.059*w, 0.061*w, 0)], steps=1), INK)
    elbow.add(box((0, -0.008, -0.054*w), (0.088*w, 0.093, 0.042), 0.018, (0, 0, 0), 3), INK, SATIN)
    elbow.add(box((0, -0.008, -0.072*w), (0.064*w, 0.064, 0.014), 0.006), 0.78, SATIN)
    for j in range(2):
        elbow.add(box((0, -0.016*j, -0.079*w), (0.042, 0.007, 0.005), 0.002), INK)
    elbow.add(loft([(-0.255, 0.044, 0.046, 0), (-0.205, 0.055, 0.058, 0), (-0.158, 0.06, 0.063, 0),
                    (-0.15, 0.05, 0.053, 0)], steps=2), INK, SATIN)
    elbow.add(loft([(-0.186, 0.058, 0.061, 0), (-0.18, 0.064, 0.067, 0), (-0.165, 0.065, 0.068, 0),
                    (-0.159, 0.059, 0.062, 0)], steps=1), GOLD if slot == 1 else 0.95, SATIN)
    for j in range(3):
        elbow.add(box((0, -0.196-j*0.014, -0.055), (0.055, 0.008, 0.008), 0.003),
                  "576060" if j else CREAM, SATIN)
    hand = [box((0, -0.302, -0.012), (0.1, 0.088, 0.06), 0.024)]
    for n in range(4):
        x = -0.0385 + n * 0.0257
        hand.append(tube([(x, -0.33, -0.025), (x, -0.358, 0.004), (x, -0.345, 0.044),
                          (x, -0.308, 0.049)], [0.0155, 0.0165, 0.0155, 0.013]))
    hand.append(tube([(side * 0.04, -0.28, 0.0), (side * 0.06, -0.305, 0.03), (side * 0.036, -0.328, 0.062)],
                     [0.019, 0.019, 0.014]))
    elbow.add(fuse(hand, 0.0058, 520, 2), "2b3034", 0.35)
    elbow.add(box((0, -0.303, -0.044), (0.076, 0.058, 0.02), 0.008), 0.95, SATIN)
    return count + elbow.build()


args = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
RAYS = []
for index in range(28):
    height = 1 - (index + 0.5) / 28
    angle = index * 2.399963
    reach = math.sqrt(1 - height * height)
    RAYS.append(Vector((math.cos(angle) * reach, height, math.sin(angle) * reach)))
PAINT = bpy.data.materials.new("Paint")
PAINT.use_nodes = True
node = PAINT.node_tree.nodes.new("ShaderNodeVertexColor")
node.layer_name = "Paint"
PAINT.node_tree.links.new(node.outputs[0], PAINT.node_tree.nodes["Principled BSDF"].inputs[0])
for hero, style in LOOKS.items():
    total = make_head(hero, style) + make_chest(hero, style) + make_hips(hero, style)
    for limb in range(2):
        total += make_leg(hero, style, limb) + make_arm(hero, style, limb)
    print(f"HERO {hero}: {total} triangles")
bpy.ops.export_scene.gltf(filepath=args[0], export_format="GLB", export_yup=True, export_apply=False,
                          export_texcoords=True, export_materials="NONE", export_animations=False,
                          export_vertex_color="ACTIVE",
                          export_active_vertex_color_when_no_material=True)
if len(args) > 1:
    # Keep the export channels intact while previewing team colours and irises in Blender.
    node.layer_name = "Preview"
    for obj in bpy.data.objects:
        slot = int(obj.name[1])
        team = rgb("009eff" if slot == 1 else "ff5322")
        mesh = obj.data
        if obj.name.endswith("_lens"):
            glass = bpy.data.materials.new(obj.name)
            glass.diffuse_color = (0.08, 0.24, 0.32, 0.28)
            glass.use_nodes = True
            surface = glass.node_tree.nodes["Principled BSDF"]
            surface.inputs["Base Color"].default_value = glass.diffuse_color
            surface.inputs["Roughness"].default_value = 0.16
            surface.inputs["Alpha"].default_value = 0.28
            mesh.materials[0] = glass
        layer = mesh.color_attributes.new("Preview", "FLOAT_COLOR", "POINT")
        paint = mesh.color_attributes["Paint"]
        for v, src, dest in zip(mesh.vertices, paint.data, layer.data):
            tone = src.color[:3]
            if "_eye" in obj.name:
                if src.color[3] < 0.9:
                    side = 1 if obj.name.endswith("1") else -1
                    radius = (0, 0.020, 0.018, 0.016)[slot]
                    x = (v.co.x + side * 0.004) / radius
                    y = (v.co.z - 0.001) / radius
                    r = math.hypot(x, y)
                    tone = rgb("fff3df") if r > 1 else rgb("161226")
                    if 0.53 < r < 0.89:
                        tone = mix(rgb(LOOKS[slot]["iris"]), tone, 0.6 + y)
                    if math.hypot(x - 0.27, y - 0.34) < 0.2:
                        tone = rgb(WHITE)
            elif src.color[3] > 0.51:
                tone = tuple(a * b for a, b in zip(tone, team))
            dest.color_srgb = (*tone, 1.0)
        mesh.color_attributes.active_color = paint
        obj.location.x += (slot - 2) * 1.1
    bpy.ops.wm.save_as_mainfile(filepath=args[1], compress=True)
