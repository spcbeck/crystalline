import os
import random
import sys
import bpy
import bmesh
from mathutils import Matrix, Vector


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def get_or_create_mat(name, color, roughness=0.7, metallic=0.0):
    mat = bpy.data.materials.get(name)
    if mat is None:
        mat = bpy.data.materials.new(name=name)
        mat.use_nodes = True
        bsdf = mat.node_tree.nodes.get("Principled BSDF")
        if bsdf:
            bsdf.inputs["Base Color"].default_value = (*color, 1.0)
            bsdf.inputs["Roughness"].default_value = roughness
            bsdf.inputs["Metallic"].default_value = metallic
    return mat


def add_box(bm, center, size, rot_matrix=None, mat_idx=0):
    mat = Matrix.Translation(Vector(center))
    if rot_matrix is not None:
        mat = mat @ rot_matrix
    scale = Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=mat @ scale)
    verts = ret["verts"]
    vert_set = set(verts)
    for f in bm.faces:
        if all(v in vert_set for v in f.verts):
            f.material_index = mat_idx


def add_beam(bm, p0, p1, radius, mat_idx=0):
    v0 = Vector(p0)
    v1 = Vector(p1)
    diff = v1 - v0
    length = diff.length
    if length < 1e-5:
        return
    mid = (v0 + v1) * 0.5
    z_axis = Vector((0.0, 0.0, 1.0))
    quat = z_axis.rotation_difference(diff.normalized())
    w = radius * 2.0
    add_box(bm, mid, (w, w, length), quat.to_matrix().to_4x4(), mat_idx=mat_idx)


def finalize_mesh(bm, name, materials):
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    uv_layer = bm.loops.layers.uv.verify()
    for f in bm.faces:
        for loop in f.loops:
            co = loop.vert.co
            loop[uv_layer].uv = (co.x * 0.25 + co.z * 0.25, co.y * 0.25)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for mat in materials:
        mesh.materials.append(mat)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)


def build_truss(seed, bays_x=4, bays_y=3, bays_z=4, bay_size=4.0, beam_radius=0.14):
    rng = random.Random(seed)
    bm = bmesh.new()
    # Columns and X/Z beams
    for ix in range(bays_x + 1):
        for iz in range(bays_z + 1):
            x = ix * bay_size
            z = iz * bay_size
            for iy in range(bays_y):
                add_beam(bm, (x, z, iy * bay_size), (x, z, (iy + 1) * bay_size), beam_radius, mat_idx=0)

    for iy in range(bays_y + 1):
        y = iy * bay_size
        for iz in range(bays_z + 1):
            z = iz * bay_size
            for ix in range(bays_x):
                add_beam(bm, (ix * bay_size, z, y), ((ix + 1) * bay_size, z, y), beam_radius, mat_idx=0)
        for ix in range(bays_x + 1):
            x = ix * bay_size
            for iz in range(bays_z):
                add_beam(bm, (x, iz * bay_size, y), (x, (iz + 1) * bay_size, y), beam_radius, mat_idx=0)

    # Diagonal cross-braces on perimeter faces + corner gussets
    for iy in range(bays_y):
        y0 = iy * bay_size
        y1 = (iy + 1) * bay_size
        for ix in range(bays_x):
            x0, x1 = ix * bay_size, (ix + 1) * bay_size
            for iz in (0, bays_z):
                z = iz * bay_size
                if rng.random() > 0.15:
                    add_beam(bm, (x0, z, y0), (x1, z, y1), beam_radius * 0.72, mat_idx=1)
                if rng.random() > 0.15:
                    add_beam(bm, (x1, z, y0), (x0, z, y1), beam_radius * 0.72, mat_idx=1)
        for iz in range(bays_z):
            z0, z1 = iz * bay_size, (iz + 1) * bay_size
            for ix in (0, bays_x):
                x = ix * bay_size
                if rng.random() > 0.15:
                    add_beam(bm, (x, z0, y0), (x, z1, y1), beam_radius * 0.72, mat_idx=1)
                if rng.random() > 0.15:
                    add_beam(bm, (x, z1, y0), (x, z0, y1), beam_radius * 0.72, mat_idx=1)

    # Joint gusset plates
    for iy in range(bays_y + 1):
        y = iy * bay_size
        for ix in (0, bays_x):
            for iz in (0, bays_z):
                add_box(bm, (ix * bay_size, iz * bay_size, y), (0.48, 0.48, 0.48), mat_idx=1)

    # Catwalk deck slabs + handrail posts and top/mid rails
    deck_w = bays_x * bay_size
    deck_d = bays_z * bay_size * 0.35
    cy = bays_z * bay_size * 0.5
    for iy in range(1, bays_y):
        y = iy * bay_size
        add_box(bm, (deck_w * 0.5, cy, y + 0.06), (deck_w, deck_d, 0.12), mat_idx=2)
        for side in (-1.0, 1.0):
            ry = cy + side * (deck_d * 0.5 - 0.05)
            add_beam(bm, (0.0, ry, y + 1.0), (deck_w, ry, y + 1.0), 0.035, mat_idx=2)
            add_beam(bm, (0.0, ry, y + 0.52), (deck_w, ry, y + 0.52), 0.025, mat_idx=2)
            for ix in range(bays_x + 1):
                add_beam(bm, (ix * bay_size, ry, y + 0.12), (ix * bay_size, ry, y + 1.02), 0.035, mat_idx=2)

    mats = [
        get_or_create_mat("SteelFrame", (0.35, 0.38, 0.42), 0.45, 0.85),
        get_or_create_mat("BraceSteel", (0.48, 0.32, 0.22), 0.55, 0.75),
        get_or_create_mat("CatwalkDeck", (0.24, 0.25, 0.27), 0.75, 0.4),
    ]
    finalize_mesh(bm, "TrussMesh", mats)


def build_building(seed, width=10.0, depth=12.0, stories=3, story_height=3.2):
    rng = random.Random(seed)
    bm = bmesh.new()
    total_h = stories * story_height
    add_box(bm, (0.0, 0.0, total_h * 0.5), (width, depth, total_h), mat_idx=0)

    for s in range(stories):
        z_base = s * story_height
        add_box(bm, (0.0, 0.0, z_base + 0.08), (width + 0.28, depth + 0.28, 0.16), mat_idx=1)
        # Front and back facades (3 windows each)
        for c in range(3):
            wx = -width * 0.5 + (c + 0.5) * (width / 3.0)
            for side in (-1.0, 1.0):
                if s == 0 and side < 0 and c == 1:
                    continue
                wy = side * (depth * 0.5 + 0.04)
                wz = z_base + story_height * 0.55
                add_box(bm, (wx, wy, wz), (1.2, 0.10, 1.5), mat_idx=2)
                add_box(bm, (wx, wy + side * 0.04, wz - 0.78), (1.36, 0.18, 0.10), mat_idx=1)
                add_box(bm, (wx, wy + side * 0.04, wz + 0.78), (1.36, 0.14, 0.10), mat_idx=1)
                add_box(bm, (wx, wy + side * 0.04, wz), (0.07, 0.08, 1.48), mat_idx=1)
                add_box(bm, (wx, wy + side * 0.04, wz), (1.18, 0.08, 0.07), mat_idx=1)
        # Side facades (3 windows each)
        for c in range(3):
            wy = -depth * 0.5 + (c + 0.5) * (depth / 3.0)
            for side in (-1.0, 1.0):
                wx = side * (width * 0.5 + 0.04)
                wz = z_base + story_height * 0.55
                add_box(bm, (wx, wy, wz), (0.10, 1.2, 1.5), mat_idx=2)
                add_box(bm, (wx + side * 0.04, wy, wz - 0.78), (0.18, 1.36, 0.10), mat_idx=1)
                add_box(bm, (wx + side * 0.04, wy, wz + 0.78), (0.14, 1.36, 0.10), mat_idx=1)
                add_box(bm, (wx + side * 0.04, wy, wz), (0.08, 0.07, 1.48), mat_idx=1)
                add_box(bm, (wx + side * 0.04, wy, wz), (0.08, 1.18, 0.07), mat_idx=1)

    # Door + frame + porch + columns + railings + 5 stairs
    add_box(bm, (0.0, -depth * 0.5 - 0.05, 1.15), (1.4, 0.12, 2.3), mat_idx=3)
    add_box(bm, (0.0, -depth * 0.5 - 0.07, 2.36), (1.7, 0.18, 0.14), mat_idx=1)
    add_box(bm, (0.0, -depth * 0.5 - 1.2, 0.35), (3.8, 2.4, 0.7), mat_idx=1)
    add_box(bm, (0.0, -depth * 0.5 - 1.2, 2.9), (4.0, 2.6, 0.18), mat_idx=4)
    for px in (-1.75, 1.75):
        add_box(bm, (px, -depth * 0.5 - 2.25, 1.75), (0.18, 0.18, 2.2), mat_idx=1)
    for step in range(5):
        add_box(bm, (0.0, -depth * 0.5 - 2.4 - step * 0.36, 0.65 - step * 0.14), (2.2, 0.38, 0.14), mat_idx=1)

    # Multi-tier hip roof + eaves + rooftop HVAC & chimney
    roof_h = 2.4
    add_box(bm, (0.0, 0.0, total_h + 0.08), (width + 0.8, depth + 0.8, 0.16), mat_idx=1)
    for tier in range(4):
        t = tier / 4.0
        w_t = (width + 0.6) * (1.0 - t * 0.72)
        d_t = (depth + 0.6) * (1.0 - t * 0.72)
        add_box(bm, (0.0, 0.0, total_h + (tier + 0.5) * (roof_h / 4.0)), (w_t, d_t, roof_h / 4.0), mat_idx=4)
    add_box(bm, (rng.uniform(-1.2, 1.2), rng.uniform(-1.2, 1.2), total_h + roof_h + 0.45), (1.4, 1.4, 0.9), mat_idx=1)
    add_box(bm, (-2.2, 1.5, total_h + 1.1), (1.1, 0.8, 0.7), mat_idx=3)

    mats = [
        get_or_create_mat("WallBrick", (0.62, 0.54, 0.46), 0.85, 0.0),
        get_or_create_mat("TrimStone", (0.76, 0.74, 0.70), 0.75, 0.0),
        get_or_create_mat("WindowGlass", (0.16, 0.28, 0.38), 0.12, 0.2),
        get_or_create_mat("MetalFixture", (0.28, 0.24, 0.22), 0.55, 0.5),
        get_or_create_mat("RoofSlate", (0.25, 0.27, 0.30), 0.80, 0.0),
    ]
    finalize_mesh(bm, "BuildingMesh", mats)


def main():
    argv = sys.argv[sys.argv.index("--") + 1 :]
    kind = argv[0]
    out_path = argv[1]
    variations = int(argv[2]) if len(argv) > 2 else 1
    base_seed = int(argv[3]) if len(argv) > 3 else 1983

    if variations <= 1:
        clear_scene()
        if kind == "truss":
            build_truss(base_seed)
        else:
            build_building(base_seed)
        bpy.ops.export_scene.gltf(filepath=out_path, export_format="GLB", export_apply=True)
    else:
        os.makedirs(out_path, exist_ok=True)
        for i in range(variations):
            clear_scene()
            seed = base_seed + i
            if kind == "truss":
                build_truss(seed)
            else:
                build_building(seed)
            file_path = os.path.join(out_path, f"{kind}_v{i+1:02d}.glb")
            bpy.ops.export_scene.gltf(filepath=file_path, export_format="GLB", export_apply=True)


if __name__ == "__main__":
    main()
