require "./spec_helper"

describe Crystalline::Generators do
  it "generates deterministic truss, tree, and building GLBs" do
    with_temp_dir do |dir|
      {"truss", "tree", "building"}.each do |kind|
        yaml = Crystalline.starter_recipe_yaml(kind)
        r1 = Crystalline::Recipe.from_yaml(yaml)
        r2 = Crystalline::Recipe.from_yaml(yaml)
        r_diff = r1.with_seed(999_u64)

        doc1 = Crystalline.generate(r1)
        doc2 = Crystalline.generate(r2)
        doc_diff = Crystalline.generate(r_diff)

        doc1.total_triangles.should be > 0
        doc1.primitives.map(&.positions).should eq(doc2.primitives.map(&.positions))
        if kind != "building"
          doc1.primitives.map(&.positions).should_not eq(doc_diff.primitives.map(&.positions))
        end

        glb_path = File.join(dir, "#{kind}.glb")
        Crystalline::GlbWriter.write(doc1, glb_path)
        File.size(glb_path).should be > 100
      end
    end
  end

  it "supports flat parapet buildings and custom tree recursion depth" do
    flat_recipe = Crystalline::Recipe.from_yaml(<<-YAML)
      kind: building
      name: FlatShop
      seed: 7
      params:
        width: 12.0
        depth: 10.0
        stories: 2
        roof_style: flat
        with_porch: false
      YAML
    flat_doc = Crystalline.generate(flat_recipe)
    flat_doc.total_triangles.should be > 10

    deep_tree = Crystalline::Recipe.from_yaml(<<-YAML)
      kind: tree
      name: DeepTree
      seed: 11
      params:
        max_order: 3
        scaffold_limbs: 4
      YAML
    shallow_tree = Crystalline::Recipe.from_yaml(<<-YAML)
      kind: tree
      name: ShallowTree
      seed: 11
      params:
        max_order: 1
        scaffold_limbs: 4
      YAML
    Crystalline.generate(deep_tree).total_triangles.should be > Crystalline.generate(shallow_tree).total_triangles
  end

  it "supports l_shape, u_shape, and custom polygon footprints for buildings plus typed errors and overrides" do
    %w[l_shape u_shape].each do |shape|
      recipe = Crystalline::Recipe.from_yaml(<<-YAML)
        kind: building
        name: Poly_#{shape}
        seed: 42
        params:
          width: 10.0
          depth: 12.0
          stories: 2
          footprint_shape: #{shape}
        YAML
      doc = Crystalline.generate(recipe)
      doc.total_triangles.should be > 30
    end

    custom = Crystalline::Recipe.from_yaml(<<-YAML)
      kind: building
      name: CustomPoly
      seed: 5
      variations: 2
      params:
        stories: 1
        footprint:
          - [-2.0, -2.0]
          - [3.0, -2.0]
          - [3.0, 1.0]
          - [0.0, 1.0]
          - [0.0, 3.0]
          - [-2.0, 3.0]
      YAML
    overridden = custom.with_overrides(seed_override: 99_u64)
    overridden.seed.should eq(99_u64)
    overridden.variations.should eq(2)
    Crystalline.generate(overridden).total_triangles.should be > 20

    expect_raises(Crystalline::GeneratorError) do
      Crystalline.generate(Crystalline::Recipe.new("unknown_kind"))
    end
    expect_raises(Crystalline::RecipeError) do
      Crystalline::Recipe.from_yaml("kind: building\nvariations: 0\n")
    end
  end

  it "supports hip roofs, windows/doors, conifer/shrub trees, truss catwalks, and all streetscape parts" do
    # Building hip roof + windows + door + rooftop variation
    hip_a = Crystalline::Recipe.from_yaml(<<-YAML)
      kind: building
      name: HipVilla
      seed: 12
      params:
        width: 8.5
        depth: 10.5
        stories: 2
        roof_style: hip
        with_windows: true
        with_door: true
        with_rooftop_details: true
      YAML
    hip_b = hip_a.with_seed(999_u64)
    doc_a = Crystalline.generate(hip_a)
    doc_b = Crystalline.generate(hip_b)
    doc_a.total_triangles.should be > 100
    doc_a.active_material_count.should be >= 5
    doc_a.primitives.map(&.positions).should_not eq(doc_b.primitives.map(&.positions))

    # Conifer & Shrub trees
    {"conifer", "shrub"}.each do |style|
      tree_rec = Crystalline::Recipe.from_yaml("kind: tree\nname: Tree_#{style}\nseed: 33\nparams:\n  style: #{style}\n")
      tree_doc = Crystalline.generate(tree_rec)
      tree_doc.total_triangles.should be > 40
    end

    # Truss brace styles + catwalks
    truss_cat = Crystalline::Recipe.from_yaml(<<-YAML)
      kind: truss
      name: CatwalkTower
      seed: 88
      params:
        bays_x: 2
        bays_y: 3
        bays_z: 2
        brace_style: single
        with_gussets: true
        with_catwalks: true
      YAML
    cat_doc = Crystalline.generate(truss_cat)
    cat_doc.total_triangles.should be > 100

    # Streetscape parts
    {"lamp", "bollard", "bench", "kiosk", "kit"}.each do |part|
      st_rec = Crystalline::Recipe.from_yaml("kind: streetscape\nname: Street_#{part}\nseed: 7\nparams:\n  part: #{part}\n")
      st_doc = Crystalline.generate(st_rec)
      st_doc.total_triangles.should be > 20
      st_doc.primitives.reject(&.empty?).each(&.has_uv2?.should be_true)
    end

    no_uv2 = Crystalline::Recipe.from_yaml("kind: building\nname: NoUv2\nemit_uv2: false\n")
    no_uv2_doc = Crystalline.generate(no_uv2)
    no_uv2_doc.primitives.reject(&.empty?).each(&.has_uv2?.should be_false)
  end
end
