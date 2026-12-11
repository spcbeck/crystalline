require "./spec_helper"
require "json"

private def parse_glb_json(path : String) : JSON::Any
  File.open(path, "rb") do |file|
    magic = file.read_bytes(UInt32, IO::ByteFormat::LittleEndian)
    magic.should eq(0x46546C67_u32)
    file.read_bytes(UInt32, IO::ByteFormat::LittleEndian)
    file.read_bytes(UInt32, IO::ByteFormat::LittleEndian)
    chunk_len = file.read_bytes(UInt32, IO::ByteFormat::LittleEndian)
    chunk_type = file.read_bytes(UInt32, IO::ByteFormat::LittleEndian)
    chunk_type.should eq(0x4E4F534A_u32)
    json_bytes = Bytes.new(chunk_len)
    file.read_fully(json_bytes)
    JSON.parse(String.new(json_bytes))
  end
end

describe "Crystalline KHR_physics_rigid_bodies and KHR_implicit_shapes" do
  it "keeps GLB output free of physics extensions when emit_physics is false" do
    with_temp_dir do |dir|
      recipe = Crystalline::Recipe.from_yaml(<<-YAML)
          kind: truss
          name: PlainTruss
          seed: 7
          emit_physics: false
        YAML
      out_path = File.join(dir, "plain.glb")
      doc = Crystalline.generate(recipe)
      doc.colliders.should be_empty
      Crystalline::GlbWriter.write(doc, out_path)

      gltf = parse_glb_json(out_path)
      gltf["extensionsUsed"]?.should be_nil
      gltf["extensions"]?.should be_nil
      gltf["nodes"].as_a.size.should eq(1)
    end
  end

  it "fits box, sphere, and capsule implicit colliders and writes valid glTF physics extensions" do
    with_temp_dir do |dir|
      box_recipe = Crystalline::Recipe.from_yaml(<<-YAML)
          kind: building
          name: TestBuilding
          seed: 42
          emit_physics: true
          physics_shape: box
          physics_mass: 25.0
        YAML
      box_doc = Crystalline.generate(box_recipe)
      box_doc.colliders.size.should eq(1)
      box_doc.colliders[0].shape_type.should eq("box")
      box_path = File.join(dir, "building.glb")
      Crystalline::GlbWriter.write(box_doc, box_path)

      gltf = parse_glb_json(box_path)
      gltf["extensionsUsed"].as_a.map(&.as_s).should eq(["KHR_implicit_shapes", "KHR_physics_rigid_bodies"])
      shapes = gltf["extensions"]["KHR_implicit_shapes"]["shapes"].as_a
      shapes.size.should eq(1)
      shapes[0]["type"].as_s.should eq("box")
      shapes[0]["box"]["size"].as_a.map(&.as_f).all? { |val| val > 0.0 }.should be_true

      nodes = gltf["nodes"].as_a
      nodes.size.should eq(2)
      nodes[0]["children"].as_a.map(&.as_i).should eq([1])
      rb = nodes[1]["extensions"]["KHR_physics_rigid_bodies"]
      rb["collider"]["geometry"]["shape"].as_i.should eq(0)
      rb["motion"]["mass"].as_f.should eq(25.0)

      sphere_recipe = box_recipe.with_overrides(physics_shape_override: "sphere", physics_mass_override: 3.5)
      sphere_doc = Crystalline.generate(sphere_recipe)
      sphere_doc.colliders[0].shape_type.should eq("sphere")
      sphere_doc.colliders[0].radius.should be > 0.0

      tall_tree = Crystalline::Recipe.from_yaml(<<-YAML)
          kind: tree
          name: TallPine
          seed: 11
          emit_physics: true
          physics_shape: auto
        YAML
      tree_doc = Crystalline.generate(tall_tree)
      tree_doc.colliders.size.should eq(1)
      {"capsule", "box"}.includes?(tree_doc.colliders[0].shape_type).should be_true

      cap_recipe = box_recipe.with_overrides(physics_shape_override: "capsule")
      cap_doc = Crystalline.generate(cap_recipe)
      cap_path = File.join(dir, "cap.glb")
      Crystalline::GlbWriter.write(cap_doc, cap_path)
      cap_gltf = parse_glb_json(cap_path)
      cap_shape = cap_gltf["extensions"]["KHR_implicit_shapes"]["shapes"][0]
      cap_shape["type"].as_s.should eq("capsule")
      cap_shape["capsule"]["height"].as_f.should be > 0.0
      cap_shape["capsule"]["radiusTop"].as_f.should be > 0.0
    end
  end

  it "validates physics_shape and physics_mass in Recipe" do
    expect_raises(Crystalline::RecipeError, /physics_shape/) do
      Crystalline::Recipe.from_yaml("kind: truss\nphysics_shape: pyramid")
    end
    expect_raises(Crystalline::RecipeError, /physics_mass/) do
      Crystalline::Recipe.from_yaml("kind: truss\nphysics_mass: -2.0")
    end
  end
end
