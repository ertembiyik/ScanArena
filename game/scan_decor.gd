extends RefCounted

const TILE := 8.0
const BIN := 0.6
const LIMIT := 16
var items: Array[Dictionary] = []


func measure(
	objects: Array[Dictionary],
	origin: Vector2,
	points: PackedVector3Array,
	colors: PackedColorArray
) -> void:
	items.clear()
	if points.is_empty() or points.size() != colors.size():
		return
	var tiles := {}
	var surfaces := []
	for obj in objects:
		if obj.kind not in ["table", "counter", "coffee", "sofa", "bed", "vanity", "chair"]:
			continue
		var r: Rect2 = obj.rect
		if obj.kind == "bed":
			r = r.grow(1.5)
		var lo := (r.position / TILE).floor()
		var hi := (r.end / TILE).floor()
		var surface := {"obj": obj, "bounds": r, "samples": [], "inside": PackedInt32Array()}
		surfaces.append(surface)
		for x in range(lo.x, hi.x + 1):
			for z in range(lo.y, hi.y + 1):
				tiles.get_or_add(Vector2i(x, z), []).append(surface)
	for i in points.size():
		var p := points[i]
		if p.y < 2 or p.y > 22.5:
			continue
		var xy := Vector2(p.x, p.z) - origin
		var key := Vector2i((xy / TILE).floor())
		if not tiles.has(key):
			continue
		for surface in tiles[key]:
			var obj: Dictionary = surface.obj
			var rise: float = p.y - obj.height
			if not surface.bounds.has_point(xy):
				continue
			surface.inside.append(i)
			if rise > 0.65 and rise < 5.8:
				surface.samples.append(i)
	for surface in surfaces:
		preload("res://scan_surface.gd").measure(
			surface.obj, surface.inside, origin, points, colors
		)
		if surface.obj.kind == "sofa":
			_upholstery(surface, objects, origin, points, colors)
		elif surface.obj.kind in ["counter", "table", "coffee"] and items.size() < LIMIT:
			_tabletop(surface, origin, points, colors)


func _tabletop(
	surface, origin: Vector2, points: PackedVector3Array, colors: PackedColorArray
) -> void:
	var obj: Dictionary = surface.obj
	var r: Rect2 = obj.rect
	var usable := r.grow(-0.3)
	if obj.kind == "counter":
		var side: Vector2 = obj.back.orthogonal().abs() * obj.get("oven", 0)
		usable.position -= side.min(Vector2.ZERO) * 5.65
		usable.size -= side.abs() * 5.65
		if not usable.has_area():
			return
	var cells := {}
	for i in surface.samples:
		var p := Vector2(points[i].x, points[i].z) - origin
		if usable.has_point(p):
			cells.get_or_add(Vector2i(((p - r.position) / BIN).floor()), []).append(i)
	for first in cells.keys():
		if not cells.has(first) or items.size() >= LIMIT:
			continue
		var pending := [first]
		var group := []
		while not pending.is_empty():
			var cell: Vector2i = pending.pop_back()
			if not cells.has(cell):
				continue
			group.append_array(cells[cell])
			cells.erase(cell)
			for x in range(-1, 2):
				for z in range(-1, 2):
					var adjacent := cell + Vector2i(x, z)
					if cells.has(adjacent):
						pending.append(adjacent)
		if group.size() >= 8:
			_fit(group, obj, usable, origin, points, colors)


func _fit(
	group, obj, usable: Rect2, origin: Vector2, points: PackedVector3Array, colors: PackedColorArray
) -> void:
	var center := Vector2.ZERO
	var dye := Color(0, 0, 0, 0)
	var bounds := AABB(points[group[0]], Vector3.ZERO)
	for i in group:
		center += Vector2(points[i].x, points[i].z)
		dye += colors[i]
		bounds = bounds.expand(points[i])
	center /= group.size()
	dye /= group.size()
	var h: float = bounds.end.y - obj.height
	if h > 3.5 or bounds.position.y - obj.height > 1.0 or bounds.size.y < 0.45:
		return
	var pos := center - origin
	var base: float = obj.height + (0.13 if obj.kind == "counter" else 0.0)
	var span := maxf(bounds.size.x, bounds.size.z)
	if span <= 1.65:
		var radius := clampf(span * 0.48, 0.32, 0.77)
		if span < 0.32 or h < 0.95 or not usable.grow(0.28 - radius).has_point(pos):
			return
		if (
			obj.kind == "coffee"
			and (
				pos.distance_to(obj.rect.get_center()) + radius
				> minf(obj.rect.size.x, obj.rect.size.y) * 0.5
			)
		):
			return
		items.append(
			{
				"kind": "vessel",
				"position": Vector3(pos.x, base, pos.y),
				"radius": radius,
				"height": h,
				"color": dye
			}
		)
	elif obj.kind == "table" and h >= 1.45 and h <= 2.8 and group.size() >= 24 and dye.v < 0.44:
		_screen(group, points, center, pos, base, usable)


func _screen(
	group, points: PackedVector3Array, center: Vector2, pos: Vector2, base: float, usable: Rect2
) -> void:
	# A tilted lid has a narrow footprint and shifts sideways with height.
	var covariance := Vector2.ZERO
	var lean := Vector2.ZERO
	for i in group:
		var d := Vector2(points[i].x, points[i].z) - center
		covariance += Vector2(d.x * d.x - d.y * d.y, 2 * d.x * d.y)
		lean += d * (points[i].y - base)
	var axis := Vector2.from_angle(covariance.angle() * 0.5)
	var normal := axis.orthogonal()
	var offset: float = normal.dot(lean) / group.size()
	if absf(offset) < 0.024:
		return
	normal *= signf(offset)
	var spread := Vector2.ZERO
	for i in group:
		var d := Vector2(points[i].x, points[i].z) - center
		var local := Vector2(d.dot(axis), d.dot(normal))
		spread += local * local
	spread /= group.size()
	if spread.x < 0.5 or spread.x > 1.7 or spread.y > 0.23:
		return
	pos -= normal * 1.22
	var half := axis.abs() * 1.55 + normal.abs() * 1.05
	if usable.grow(0.3).encloses(Rect2(pos - half, half * 2)):
		items.append(
			{
				"kind": "laptop",
				"position": Vector3(pos.x, base, pos.y),
				"yaw": atan2(normal.x, normal.y)
			}
		)


func _fit_sofa(surface, origin: Vector2, points: PackedVector3Array, normals: Array) -> void:
	var obj: Dictionary = surface.obj
	var rect: Rect2 = obj.rect
	var back: Vector2 = obj.back
	var across := back.orthogonal().abs()
	var length := rect.size.dot(across)
	var depth := rect.size.dot(back.abs())
	var profile := {}
	var sides := [{}, {}]
	for i in surface.samples:
		var p := points[i]
		var d := Vector2(p.x, p.z) - origin - rect.get_center()
		var u := d.dot(across)
		var v := depth * 0.5 - d.dot(back)
		var rise: float = p.y - obj.height
		if v < 2.4 and rise > 1.6:
			var bin := floori((u + length * 0.5) / BIN)
			profile.get_or_add(bin, []).append(rise)
		elif v > 2.6 and length * 0.5 - absf(u) < 1.6 and rise > 1.0:
			sides[int(u > 0)].get_or_add(floori(v / BIN), []).append(rise)
	var tops := _tops(profile)
	if tops.size() * BIN >= length * 0.5:
		obj.pad_height = clampf(tops[tops.size() / 2], 2.0, 5.0)
	obj.arms = []
	for i in 2:
		var side := across * (2 * i - 1)
		if side in normals:
			continue
		var heights := _tops(sides[i])
		if heights.size() < 4 or heights.size() * BIN < (depth - 2.6) * 0.56:
			continue
		var h := heights[heights.size() / 2]
		if h < 1.25 or h > 3.1 or heights[-2] - heights[1] > 0.85:
			continue
		obj.arms.append({"side": side, "height": h})


func _tops(profile: Dictionary) -> PackedFloat32Array:
	# A few high returns from a wall must not lift the entire cushion.
	var tops := PackedFloat32Array()
	for values in profile.values():
		if values.size() >= 3:
			values.sort()
			tops.append(values[values.size() * 4 / 5])
	tops.sort()
	return tops


func _upholstery(
	surface, objects, origin: Vector2, points: PackedVector3Array, colors: PackedColorArray
) -> void:
	var obj: Dictionary = surface.obj
	var r: Rect2 = obj.rect
	var normals := [obj.back]
	for other in objects:
		if (
			other.kind != "sofa"
			or absf(other.height - obj.height) > 0.25
			or other.back.dot(obj.back) != 0
		):
			continue
		var corner: Vector2 = r.get_center() + (other.back - obj.back) * r.size * 0.5
		var end: Vector2 = other.rect.get_center() + (obj.back + other.back) * other.rect.size * 0.5
		if corner.distance_to(end) <= 0.1:
			normals.append(other.back)
	_fit_sofa(surface, origin, points, normals)
	for back: Vector2 in normals:
		var along := back.orthogonal().abs()
		var edge := r.get_center() + back * r.size * 0.5
		var bins := {}
		var pads := {}
		var plain := 0
		for i in surface.samples:
			var p := points[i]
			var d := Vector2(p.x, p.z) - origin - edge
			if absf(p.y - obj.height - 3.25) > 1.1 or absf(d.dot(back)) > 4.8:
				continue
			var index := floori((d.dot(along) + r.size.dot(along) * 0.5) / BIN)
			if d.dot(back) < -2.9:
				if p.y - obj.height > 2.5:
					pads[index] = pads.get(index, Color(0, 0, 0, 0)) + colors[i]
				continue
			var bucket: Color = bins.get(index, Color(0, 0, 0, 0))
			bins[index] = bucket + colors[i]
			if colors[i].v > 0.5:
				plain += 1
		if plain < 30:
			continue
		var length := r.size.dot(along)
		var point := Vector3(edge.x, obj.height, edge.y)
		var normal := Vector3(back.x, 0, back.y)
		var rise: float = obj.get("pad_height", 3.47) + 0.08
		_fabric_strip(bins, point + Vector3.UP * rise, normal, length, "throw")
		_fabric_strip(pads, point - normal * 3.39 + Vector3.UP * 1.82, normal, length, "pillow")


func _fabric_strip(
	bins: Dictionary, center: Vector3, back: Vector3, length: float, kind: String
) -> void:
	if items.size() >= LIMIT:
		return
	var sum := Color(0, 0, 0, 0)
	var run := 0
	for i in range(ceili(length / BIN) + 1):
		var sample: Color = bins.get(i, Color(0, 0, 0, 0))
		if sample.a >= 3 and sample.v / sample.a < 0.31:
			sum += sample
			run += 1
			continue
		if run >= 4 and run <= 10 and sum.a >= 24:
			var along := back.cross(Vector3.UP).abs()
			var at := center + along * ((i - run * 0.5) * BIN - length * 0.5)
			items.append(
				{
					"kind": kind,
					"position": at,
					"width": run * BIN,
					"back": back,
					"color": sum / sum.a
				}
			)
			return
		sum = Color(0, 0, 0, 0)
		run = 0


func furnish(home) -> void:
	for item in items:
		var at: Vector3 = item.position
		match item.kind:
			"laptop":
				var start: int = home.get_child_count()
				home.laptop(at)
				home.box(at + Vector3(0, 0.15, -0.6), Vector3(1.12, 0.02, 0.62), Color("495767"))
				for i in range(start, home.get_child_count()):
					var part: Node3D = home.get_child(i)
					part.position = at + (part.position - at).rotated(Vector3.UP, item.yaw)
					part.rotate_y(item.yaw)
					if part.mesh is BoxMesh and part.mesh.size.x > 2:
						part.material_override = _panel(part.mesh.size.y > 1)
				home.contact(at, 3.1, 2.1, 0.55, item.yaw)
			"vessel":
				var radius: float = item.radius
				var color: Color = item.color.lightened(0.05)
				home.tube(at + Vector3.UP * item.height * 0.5, radius, item.height, color, 0.88)
				home.hoop(at + Vector3.UP * item.height, radius, 0.045, color.lightened(0.25))
				home.tube(at + Vector3.UP * item.height, radius - 0.05, 0.018, color.darkened(0.62))
				home.contact(at, radius * 1.8, radius * 1.8, 0.5)
			"pillow":
				var side: Vector3 = item.back.cross(Vector3.UP)
				var size: Vector3 = (
					item.back.abs() * 1.9 + side.abs() * item.width + Vector3.UP * 3.9
				)
				var tint: Color = item.color.lightened(0.085)
				var pillow: MeshInstance3D = home.rounded(at, size, tint, 0.86)
				home.fabric(pillow, size, tint)
				pillow.rotate(side, -0.24)
				pillow.rotate(item.back, 0.11)
			"throw":
				_throw(home, item)


func _panel(screen: bool) -> StandardMaterial3D:
	var image := Image.create_empty(256, 128, false, Image.FORMAT_RGB8)
	image.fill(Color("1d2537") if screen else Color("647484"))
	if screen:
		for i in 11:
			var ink := Color("7ab8dd") if i % 3 else Color("efb688")
			image.fill_rect(Rect2i(19 + i % 3 * 6, 12 + 10 * i, 48 + (47 * i) % 142, 4), ink)
	else:
		for x in 12:
			for y in 5:
				image.fill_rect(Rect2i(4 + x * 21, 4 + y * 25, 17, 20), Color("152030"))
	image.generate_mipmaps()
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(image)
	material.uv1_scale = Vector3(3, 2, 1)
	material.roughness = 0.5
	return material


func _throw(home, item: Dictionary) -> void:
	var cloth := SurfaceTool.new()
	cloth.begin(Mesh.PRIMITIVE_TRIANGLES)
	var side: Vector3 = item.back.cross(Vector3.UP)
	for i in 25:
		var u := i / 24.0
		for j in 17:
			var v := j / 16.0
			var fold := 0.09 * sin(22 * u + 3 * v) + 0.07 * sin(38 * u + 3 * v)
			var drop := maxf(0, 2 * v - 1)
			var out := -2.77 + minf(1, 2 * v) * 2.75 + (0.6 + fold) * sin(drop * PI / 2)
			var lift := 0.16 + 0.17 * sin(PI * u) + fold - drop * drop * (2.3 + 0.28 * cos(8 * u))
			cloth.add_vertex(
				(
					item.position
					+ side * ((u - 0.5) * item.width + 0.18 * v)
					+ item.back * out
					+ Vector3.UP * lift
				)
			)
			if i and j:
				for k in [-18, -17, -1, -1, -17, 0]:
					cloth.add_index(i * 17 + j + k)
	cloth.generate_normals()
	var model := MeshInstance3D.new()
	model.mesh = cloth.commit()
	var mat: StandardMaterial3D = home.paint(item.color).duplicate()
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = item.color.lerp(Color("36406a"), 0.4)
	mat.metallic_specular = 0.16
	model.material_override = mat
	home.add_child(model)
