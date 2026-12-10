require "./spec_helper"

describe Crystalline::Vec3 do
  it "supports vector arithmetic, dot/cross products, and safe normalization" do
    a = Crystalline::Vec3.new(1.0, 2.0, 3.0)
    b = Crystalline::Vec3.new(4.0, -5.0, 6.0)
    (a + b).should eq(Crystalline::Vec3.new(5.0, -3.0, 9.0))
    (b - a).should eq(Crystalline::Vec3.new(3.0, -7.0, 3.0))
    (a * 2.0).should eq(Crystalline::Vec3.new(2.0, 4.0, 6.0))
    a.dot(b).should eq(12.0)

    up = Crystalline::Vec3.new(1.0, 0.0, 0.0).cross(Crystalline::Vec3.new(0.0, 0.0, -1.0))
    up.y.should be_close(1.0, 1e-9)

    zero_norm = Crystalline::Vec3.new(0.0, 0.0, 0.0).normalized
    zero_norm.length.should be_close(1.0, 1e-9)
  end
end

describe Crystalline::Rng do
  it "produces identical sequences for equal seeds and diverges across seeds" do
    r1 = Crystalline::Rng.new(42_u64)
    r2 = Crystalline::Rng.new(42_u64)
    r3 = Crystalline::Rng.new(43_u64)
    seq1 = Array.new(8) { r1.next_u64 }
    seq2 = Array.new(8) { r2.next_u64 }
    seq3 = Array.new(8) { r3.next_u64 }

    seq1.should eq(seq2)
    seq1.should_not eq(seq3)
  end
end

describe Crystalline::Geometry do
  it "builds boxes, cylinders, and swept tubes with valid normals and exports GLB" do
    doc = Crystalline::Geometry::MeshDocument.new("GeomTest")
    m = doc.add_material(Crystalline::Geometry::PbrMaterial.new("Steel", {0.7, 0.7, 0.75, 1.0}, 0.8, 0.3))
    prim = doc.primitive(m)
    prim.add_box(0.0, 0.5, 0.0, 1.0, 1.0, 1.0)
    prim.add_cylinder_y(2.0, 0.0, 0.0, 0.3, 0.2, 1.5, 8)
    prim.add_swept_tube(
      [Crystalline::Vec3.new(0.0, 0.0, 2.0), Crystalline::Vec3.new(0.2, 1.0, 2.1), Crystalline::Vec3.new(0.0, 2.0, 2.0)],
      [0.2, 0.12, 0.05],
      segs: 6, substeps: 2
    )

    doc.total_triangles.should be > 50
    (0...(prim.normals.size // 3)).each do |i|
      nx = prim.normals[i * 3].to_f64
      ny = prim.normals[i * 3 + 1].to_f64
      nz = prim.normals[i * 3 + 2].to_f64
      Math.sqrt(nx * nx + ny * ny + nz * nz).should be_close(1.0, 1e-4)
    end

    with_temp_dir do |dir|
      out_glb = File.join(dir, "geom.glb")
      Crystalline::GlbWriter.write(doc, out_glb)
      bytes = File.read(out_glb).to_slice
      bytes.size.should be > 20
      IO::ByteFormat::LittleEndian.decode(UInt32, bytes[0, 4]).should eq(Crystalline::GlbWriter::GLB_MAGIC)
      IO::ByteFormat::LittleEndian.decode(UInt32, bytes[4, 4]).should eq(Crystalline::GlbWriter::GLB_VERSION)
      json_len = IO::ByteFormat::LittleEndian.decode(UInt32, bytes[12, 4]).to_i32
      parsed = JSON.parse(String.new(bytes[20, json_len]))
      parsed["asset"]["version"].as_s.should eq("2.0")
      parsed["accessors"][0]["min"].as_a.size.should eq(3)
      parsed["accessors"][0]["max"].as_a.size.should eq(3)
    end
  end

  it "triangulates convex and concave polygons via ear clipping and extrudes with +Y/-Y caps and stairs" do
    l_shape = [
      Crystalline::Vec2.new(-3.0, -3.0),
      Crystalline::Vec2.new(3.0, -3.0),
      Crystalline::Vec2.new(3.0, 0.0),
      Crystalline::Vec2.new(0.0, 0.0),
      Crystalline::Vec2.new(0.0, 3.0),
      Crystalline::Vec2.new(-3.0, 3.0),
    ]
    oriented = Crystalline::Geometry::Polygon.orient_top_up(l_shape)
    tris = Crystalline::Geometry::Polygon.triangulate(l_shape)
    tris.size.should eq(4) # N - 2 triangles for simple hexagon

    # Verify every top cap triangle has +Y normal in Y-up right-handed space
    tris.each do |idx0, idx1, idx2|
      a = Crystalline::Vec3.new(oriented[idx0].x, 0.0, oriented[idx0].z)
      b = Crystalline::Vec3.new(oriented[idx1].x, 0.0, oriented[idx1].z)
      c = Crystalline::Vec3.new(oriented[idx2].x, 0.0, oriented[idx2].z)
      (b - a).cross(c - a).normalized.y.should be > 0.99
    end

    doc = Crystalline::Geometry::MeshDocument.new("ExtrudeTest")
    mat = doc.add_material(Crystalline::Geometry::PbrMaterial.new("Wall"))
    prim = doc.primitive(mat)
    prim.add_extruded_polygon(l_shape, 0.0, 2.5)
    prim.add_stairs(0.0, 0.0, 3.0, 2.0, 0.7, 1.0, steps: 4, facing_z: 1.0)

    # 6 side quads (12 tris) + 4 top tris + 4 bottom tris = 20 tris from polygon, plus 4*12 = 48 from stairs
    doc.total_triangles.should eq(68)
    doc.total_vertices.should eq(prim.vertex_count)
    doc.active_material_count.should eq(1)
  end

  it "builds lathed profiles, box-UV primitives, and recomputes smooth unit normals" do
    doc = Crystalline::Geometry::MeshDocument.new("LatheTest")
    m = doc.add_material(Crystalline::Geometry::PbrMaterial.new("Iron", {0.2, 0.2, 0.22, 1.0}, 0.8, 0.4))
    prim = doc.primitive(m)
    prim.add_lathe([{0.3, 0.0}, {0.3, 0.2}, {0.15, 0.6}, {0.0, 0.9}], cx: 0.0, cz: 0.0, segs: 10)
    prim.add_box_uv(2.0, 0.5, 0.0, 1.0, 1.0, 1.0, uv_scale: 0.5)
    prim.recompute_smooth_normals!

    doc.total_triangles.should be > 40
    (0...(prim.normals.size // 3)).each do |i|
      nx = prim.normals[i * 3].to_f64
      ny = prim.normals[i * 3 + 1].to_f64
      nz = prim.normals[i * 3 + 2].to_f64
      Math.sqrt(nx * nx + ny * ny + nz * nz).should be_close(1.0, 1e-4)
    end
  end
end
