# /// script
# requires-python = ">=3.12,<3.14"
# dependencies = ["av>=16", "numba>=0.63", "numpy>=2", "pillow>=11", "scipy>=1.15"]
# ///
"""Build a static, textured room from registered ScanArena video and LiDAR."""

import argparse
import json
from pathlib import Path

import av
import numpy as np
from numba import njit
from PIL import Image
from scipy.spatial import cKDTree

W, H = 720, 540
COLS, ROWS = 11, 14
RADIUS = 0.75


def frames(scan, out, tests):
    views, training, records = {}, [], {}
    for movie in sorted(scan.glob("camera-*.mov")):
        clip = int(movie.stem.split("-")[-1])
        with movie.with_suffix(".jsonl").open() as stream:
            tracked = {r["tick"]: r for r in map(json.loads, stream) if r["tracking"]}
        records[clip] = tracked
        if not tracked:
            continue
        for source, sec in tests:
            if clip != source:
                continue
            tick = min(tracked, key=lambda i: abs(i / 30 - sec))
            if abs(tick / 30 - sec) > 0.1:
                raise ValueError(f"No tracked frame within 100 ms of {clip}:{sec}")
            views[f"{clip}-{sec}"] = dict(tracked[tick], clip=clip)
        training.extend(
            (clip, t)
            for t in tracked
            if all(
                v["clip"] != clip or abs(t - v["tick"]) > 30 * RADIUS
                for v in views.values()
            )
        )
    if len(views) != len(tests) or not training:
        raise ValueError("Missing tracked video for requested views")
    atlas = Image.new("RGB", (W * COLS, H * ROWS))
    selected = {}
    for i in np.linspace(
        0, len(training) - 1, min(len(training), COLS * ROWS), dtype=int
    ):
        clip, tick = training[i]
        selected[clip, tick] = len(selected)
    poses = [None] * len(selected)
    saved = set()
    for clip, tracked in records.items():
        path = scan / f"camera-{clip:03d}.mov"
        refs = {v["tick"]: k for k, v in views.items() if v["clip"] == clip}
        with av.open(str(path)) as movie:
            for frame in movie.decode(video=0):
                tick = round(frame.time * 30)
                if tick not in refs and (clip, tick) not in selected:
                    continue
                if (frame.width, frame.height) != (1920, 1080):
                    raise ValueError("Expected 1920 × 1080 ScanArena clips")
                image = frame.to_image().crop((240, 0, 1680, 1080))
                if tick in refs:
                    saved.add(refs[tick])
                    image.transpose(Image.Transpose.ROTATE_180).resize((768, 576)).save(
                        out / f"real-{refs[tick]}.jpg", quality=95
                    )
                    continue
                index = selected[clip, tick]
                atlas.paste(image.resize((W, H)), (index % COLS * W, index // COLS * H))
                poses[index] = dict(tracked[tick], clip=clip)
    if None in poses or saved != set(views):
        raise ValueError("Camera timestamps do not match video")
    (out / "views.json").write_text(json.dumps(views))
    (out / "sources.json").write_text(json.dumps(poses))
    atlas.save(out / "atlas.jpg", quality=94)
    print(f"{len(poses)} source views, {len(views)} held-out views", flush=True)
    return poses


def load_mesh(scan):
    with (scan / "mesh.bin").open("rb") as f:
        n, m = np.fromfile(f, "<u4", 2)
        vertices = np.fromfile(f, "<f4", int(n) * 3).reshape(-1, 3)
        faces = np.fromfile(f, "<u4", int(m)).reshape(-1, 3)
    if (
        not n
        or not m
        or len(faces) * 3 != m
        or faces.max() >= n
        or not np.isfinite(vertices).all()
    ):
        raise ValueError("Invalid mesh")
    return vertices, faces


def project(points, pose):
    transform = np.asarray(pose["transform"], np.float32)
    lens = np.array(pose["intrinsics"], np.float32)
    local = (points - transform[:3, 3]) @ transform[:3, :3]
    z = -local[:, 2].copy()
    local[:, 0] = (
        local[:, 0] * lens[0, 0] / np.maximum(z, 0.01) + lens[0, 2] - 240
    ) / 2
    local[:, 1] = (-local[:, 1] * lens[1, 1] / np.maximum(z, 0.01) + lens[1, 2]) / 2
    local[:, 2] = z
    return local


@njit
def visibility(p, faces, centers, normals, eye, quality):
    depth = np.full((H, W), 100.0, np.float32)
    for a, b, c in faces:
        x, y, z = p[a]
        u, v, w = p[b]
        s, t, d = p[c]
        if (
            min(z, w, d) < 0.06
            or min(x, u, s) >= W
            or max(x, u, s) < 0
            or min(y, v, t) >= H
            or max(y, v, t) < 0
        ):
            continue
        det = (u - x) * (t - y) - (v - y) * (s - x)
        if abs(det) < 0.01:
            continue
        for j in range(max(0, int(min(y, v, t))), min(H, int(max(y, v, t)) + 1)):
            for i in range(max(0, int(min(x, u, s))), min(W, int(max(x, u, s)) + 1)):
                m = ((i + 0.5 - x) * (t - y) - (j + 0.5 - y) * (s - x)) / det
                n = ((j + 0.5 - y) * (u - x) - (i + 0.5 - x) * (v - y)) / det
                if m >= 0 and n >= 0 and m + n <= 1:
                    val = 1 / ((1 - m - n) / z + m / w + n / d)
                    depth[j, i] = min(depth[j, i], val)
    for f in range(len(faces)):
        ok = True
        margin = 80.0
        for k in range(3):
            i = faces[f, k]
            x, y, z = p[i]
            margin = min(margin, x, y, W - x, H - y)
            if z < 0.22 or margin < 3 or depth[int(y), int(x)] < z - 0.045:
                ok = False
                break
        if not ok:
            continue
        a, b, c = faces[f]
        x, y, z = (p[a] + p[b] + p[c]) / 3
        if depth[int(y), int(x)] < z - 0.035:
            continue
        ray = eye - centers[f]
        dist = np.sqrt((ray * ray).sum())
        cosine = abs((ray * normals[f]).sum()) / dist
        if cosine > 0.14:
            quality[f] = (0.32 + 0.68 * margin / 80) * cosine**1.5 / (dist + 0.55)


@njit
def regularize(scores, faces, n):
    # Keep neighbouring triangles in the same photo unless another view is clearly better.
    labels = scores.argmax(axis=0)
    counts = np.zeros(n, np.int32)
    for row in faces:
        for v in row:
            counts[v] += 1
    offsets = np.empty(n + 1, np.int32)
    offsets[0] = 0
    offsets[1:] = np.cumsum(counts)
    owners = np.empty(faces.size, np.int32)
    for f in range(len(faces)):
        if scores[labels[f], f] == 0:
            labels[f] = -1
        for v in faces[f]:
            counts[v] -= 1
            owners[offsets[v] + counts[v]] = f
    votes = np.zeros(len(scores), np.int32)
    for _ in range(4):
        for f in range(len(faces)):
            if labels[f] < 0:
                continue
            best = labels[f]
            value = scores[best, f]
            for v in faces[f]:
                for j in range(offsets[v], offsets[v + 1]):
                    k = labels[owners[j]]
                    if k >= 0:
                        votes[k] += 1
                        weight = scores[k, f] * (1 + votes[k] * 0.18)
                        if weight > value:
                            value, best = weight, k
            for v in faces[f]:
                for j in range(offsets[v], offsets[v + 1]):
                    votes[labels[owners[j]]] = 0
            labels[f] = best
    return labels


def bake(scan, out, poses):
    points, faces = load_mesh(scan)
    a, b, c = points[faces].transpose(1, 0, 2)
    centers = (a + b + c) / 3
    normals = np.cross(b - a, c - a)
    area = np.linalg.norm(normals, axis=1)
    normals /= np.maximum(area[:, None], 1e-8)
    scores = np.zeros((len(poses), len(faces)), np.float32)
    for k, pose in enumerate(poses):
        eye = np.array(pose["transform"], np.float32)[:3, 3].copy()
        visibility(project(points, pose), faces, centers, normals, eye, scores[k])
        if k % 25 == 0:
            print("Projected", k, flush=True)
    labels = regularize(scores, faces, len(points))
    uv = np.zeros((len(faces), 3, 2), np.float32)
    for k, pose in enumerate(poses):
        ids = np.where(labels == k)[0]
        pos = points[faces[ids]].reshape(-1, 3)
        coords = project(pos, pose)[:, :2] / [W, H]
        uv[ids] = ((coords + [k % COLS, k // COLS]) / [COLS, ROWS]).reshape(-1, 3, 2)
    colors = np.zeros((len(points), 3), np.float32)
    weights = np.zeros(len(points), np.float32)
    atlas = np.asarray(Image.open(out / "atlas.jpg"))
    target = np.zeros((len(faces), 3, 3), np.float32)
    for k, pose in enumerate(poses):
        ids = np.where(scores[k] > 0)[0]
        visible = faces[ids].ravel()
        xy = project(points[visible], pose)[:, :2].astype(int)
        rgb = atlas[xy[:, 1] + k // COLS * H, xy[:, 0] + k % COLS * W].astype(
            np.float32
        )
        selected = labels[ids] == k
        target[ids[selected]] = rgb.reshape(-1, 3, 3)[selected]
        sample_weight = np.repeat(scores[k, ids] ** 2, 3)
        np.add.at(weights, visible, sample_weight)
        np.add.at(colors, visible, sample_weight[:, None] * rgb)
    colors /= np.maximum(weights[:, None], 1e-8)
    missing = labels < 0
    with (scan / "points3D.ply").open("rb") as stream:
        header, separator, _ = stream.read(1024).partition(b"end_header\n")
        if not separator or not header.startswith(
            b"ply\nformat binary_little_endian 1.0"
        ):
            raise ValueError("Missing point cloud header")
        stream.seek(len(header) + len(separator))
        cloud = np.fromfile(stream, dtype=[("p", "<f4", 3), ("color", "u1", 3)])
    if not len(cloud):
        raise ValueError("Empty point cloud")
    tree = cKDTree(cloud["p"])
    idx = tree.query(points, workers=4)[1]
    colors[weights == 0] = cloud["color"][idx[weights == 0]]
    # Per-corner corrections align lighting at chart boundaries without losing detail.
    delta = np.clip((colors[faces] - target) * 0.85 + 128, 0, 255)
    packed = np.full((len(faces), 3, 4), 255, np.uint8)
    packed[:, :, :3] = delta
    packed[missing, :, :3] = colors[faces[missing]]
    packed[missing, :, 3] = 0
    with (out / "room.bin").open("wb") as f:
        points[faces].tofile(f)
        uv.tofile(f)
        packed.tofile(f)
    print(
        "Textured",
        round(100 * area[~missing].sum() / area.sum(), 2),
        "% of observed mesh area",
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("scan", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument(
        "--test",
        nargs="+",
        required=True,
        help="clip:seconds to reserve for comparison",
    )
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    tests = [(int(c), float(t)) for c, t in (v.split(":") for v in args.test)]
    bake(args.scan, args.out, frames(args.scan, args.out, tests))
