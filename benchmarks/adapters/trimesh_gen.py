import os
import random
import sys
import numpy as np
import trimesh


def make_box(center, size, rot_matrix=None):
    mesh = trimesh.creation.box(extents=size)
    tf = np.eye(4)
    if rot_matrix is not None:
        tf[:3, :3] = rot_matrix
    tf[:3, 3] = center
    mesh.apply_transform(tf)
    v = mesh.vertices
    uv = np.column_stack([v[:, 0] * 0.25 + v[:, 2] * 0.25, v[:, 1] * 0.25])
    mesh.visual = trimesh.visual.TextureVisuals(uv=uv)
    return mesh


def make_beam(p0, p1, radius):
    v0 = np.array(p0, dtype=np.float64)
    v1 = np.array(p1, dtype=np.float64)
    diff = v1 - v0
    length = float(np.linalg.norm(diff))
    if length < 1e-5:
        return None
    mid = (v0 + v1) * 0.5
    direction = diff / length
    rot = trimesh.geometry.align_vectors(np.array([0.0, 0.0, 1.0]), direction)[:3, :3]
    w = radius * 2.0
    return make_box(mid, (w, w, length), rot)


def build_truss(seed, bays_x=4, bays_y=3, bays_z=4, bay_size=4.0, beam_radius=0.14):
    rng = random.Random(seed)
    parts = []
    for ix in range(bays_x + 1):
        for iz in range(bays_z + 1):
            x = ix * bay_size
            z = iz * bay_size
            for iy in range(bays_y):
                parts.append(make_beam((x, iy * bay_size, z), (x, (iy + 1) * bay_size, z), beam_radius))

    for iy in range(bays_y + 1):
        y = iy * bay_size
        for iz in range(bays_z + 1):
            z = iz * bay_size
            for ix in range(bays_x):
                parts.append(make_beam((ix * bay_size, y, z), ((ix + 1) * bay_size, y, z), beam_radius))
        for ix in range(bays_x + 1):
            x = ix * bay_size
            for iz in range(bays_z):
                parts.append(make_beam((x, y, iz * bay_size), (x, y, (iz + 1) * bay_size), beam_radius))

    for iy in range(bays_y):
        y0 = iy * bay_size
        y1 = (iy + 1) * bay_size
        for ix in range(bays_x):
            x0, x1 = ix * bay_size, (ix + 1) * bay_size
            for iz in (0, bays_z):
                z = iz * bay_size
                if rng.random() > 0.15:
                    parts.append(make_beam((x0, y0, z), (x1, y1, z), beam_radius * 0.72))
                if rng.random() > 0.15:
                    parts.append(make_beam((x1, y0, z), (x0, y1, z), beam_radius * 0.72))
        for iz in range(bays_z):
            z0, z1 = iz * bay_size, (iz + 1) * bay_size
            for ix in (0, bays_x):
                x = ix * bay_size
                if rng.random() > 0.15:
                    parts.append(make_beam((x, y0, z0), (x, y1, z1), beam_radius * 0.72))
                if rng.random() > 0.15:
                    parts.append(make_beam((x, y0, z1), (x, y1, z0), beam_radius * 0.72))

    for iy in range(bays_y + 1):
        y = iy * bay_size
        for ix in (0, bays_x):
            for iz in (0, bays_z):
                parts.append(make_box((ix * bay_size, y, iz * bay_size), (0.48, 0.48, 0.48)))

    deck_w = bays_x * bay_size
    deck_d = bays_z * bay_size * 0.35
    cz = bays_z * bay_size * 0.5
    for iy in range(1, bays_y):
        y = iy * bay_size
        parts.append(make_box((deck_w * 0.5, y + 0.06, cz), (deck_w, 0.12, deck_d)))
        for side in (-1.0, 1.0):
            rz = cz + side * (deck_d * 0.5 - 0.05)
            parts.append(make_beam((0.0, y + 1.0, rz), (deck_w, y + 1.0, rz), 0.035))
            parts.append(make_beam((0.0, y + 0.52, rz), (deck_w, y + 0.52, rz), 0.025))
            for ix in range(bays_x + 1):
                parts.append(make_beam((ix * bay_size, y + 0.12, rz), (ix * bay_size, y + 1.02, rz), 0.035))

    return trimesh.util.concatenate([p for p in parts if p is not None])


def build_building(seed, width=10.0, depth=12.0, stories=3, story_height=3.2):
    rng = random.Random(seed)
    parts = []
    total_h = stories * story_height
    parts.append(make_box((0.0, total_h * 0.5, 0.0), (width, total_h, depth)))

    for s in range(stories):
        y_base = s * story_height
        parts.append(make_box((0.0, y_base + 0.08, 0.0), (width + 0.28, 0.16, depth + 0.28)))
        for c in range(3):
            wx = -width * 0.5 + (c + 0.5) * (width / 3.0)
            for side in (-1.0, 1.0):
                if s == 0 and side < 0 and c == 1:
                    continue
                wz = side * (depth * 0.5 + 0.04)
                wy = y_base + story_height * 0.55
                parts.append(make_box((wx, wy, wz), (1.2, 1.5, 0.10)))
                parts.append(make_box((wx, wy - 0.78, wz + side * 0.04), (1.36, 0.10, 0.18)))
                parts.append(make_box((wx, wy + 0.78, wz + side * 0.04), (1.36, 0.10, 0.14)))
                parts.append(make_box((wx, wy, wz + side * 0.04), (0.07, 1.48, 0.08)))
                parts.append(make_box((wx, wy, wz + side * 0.04), (1.18, 0.07, 0.08)))
        for c in range(3):
            wz = -depth * 0.5 + (c + 0.5) * (depth / 3.0)
            for side in (-1.0, 1.0):
                wx = side * (width * 0.5 + 0.04)
                wy = y_base + story_height * 0.55
                parts.append(make_box((wx, wy, wz), (0.10, 1.5, 1.2)))
                parts.append(make_box((wx + side * 0.04, wy - 0.78, wz), (0.18, 0.10, 1.36)))
                parts.append(make_box((wx + side * 0.04, wy + 0.78, wz), (0.14, 0.10, 1.36)))
                parts.append(make_box((wx + side * 0.04, wy, wz), (0.08, 1.48, 0.07)))
                parts.append(make_box((wx + side * 0.04, wy, wz), (0.08, 0.07, 1.18)))

    parts.append(make_box((0.0, 1.15, -depth * 0.5 - 0.05), (1.4, 2.3, 0.12)))
    parts.append(make_box((0.0, 2.36, -depth * 0.5 - 0.07), (1.7, 0.14, 0.18)))
    parts.append(make_box((0.0, 0.35, -depth * 0.5 - 1.2), (3.8, 0.7, 2.4)))
    parts.append(make_box((0.0, 2.9, -depth * 0.5 - 1.2), (4.0, 0.18, 2.6)))
    for px in (-1.75, 1.75):
        parts.append(make_box((px, 1.75, -depth * 0.5 - 2.25), (0.18, 2.2, 0.18)))
    for step in range(5):
        parts.append(make_box((0.0, 0.65 - step * 0.14, -depth * 0.5 - 2.4 - step * 0.36), (2.2, 0.14, 0.38)))

    roof_h = 2.4
    parts.append(make_box((0.0, total_h + 0.08, 0.0), (width + 0.8, 0.16, depth + 0.8)))
    for tier in range(4):
        t = tier / 4.0
        w_t = (width + 0.6) * (1.0 - t * 0.72)
        d_t = (depth + 0.6) * (1.0 - t * 0.72)
        parts.append(make_box((0.0, total_h + (tier + 0.5) * (roof_h / 4.0), 0.0), (w_t, roof_h / 4.0, d_t)))
    parts.append(make_box((rng.uniform(-1.2, 1.2), total_h + roof_h + 0.45, rng.uniform(-1.2, 1.2)), (1.4, 0.9, 1.4)))
    parts.append(make_box((-2.2, total_h + 1.1, 1.5), (1.1, 0.7, 0.8)))
    return trimesh.util.concatenate(parts)


def main():
    kind = sys.argv[1]
    out_path = sys.argv[2]
    variations = int(sys.argv[3]) if len(sys.argv) > 3 else 1
    base_seed = int(sys.argv[4]) if len(sys.argv) > 4 else 1983

    if variations <= 1:
        mesh = build_truss(base_seed) if kind == "truss" else build_building(base_seed)
        mesh.export(out_path)
    else:
        os.makedirs(out_path, exist_ok=True)
        for i in range(variations):
            seed = base_seed + i
            mesh = build_truss(seed) if kind == "truss" else build_building(seed)
            mesh.export(os.path.join(out_path, f"{kind}_v{i+1:02d}.glb"))


if __name__ == "__main__":
    main()
