require "./crystalline/errors"
require "./crystalline/math"
require "./crystalline/geometry/polygon"
require "./crystalline/geometry/mesh_builder"
require "./crystalline/geometry/uv_atlas"
require "./crystalline/glb/writer"
require "./crystalline/recipe"
require "./crystalline/generators/truss"
require "./crystalline/generators/tree"
require "./crystalline/generators/building"
require "./crystalline/generators/streetscape"

module Crystalline
  VERSION           = "0.2.1"
  RECIPE_EXTENSIONS = [".cryst.yml", ".cryst.yaml", ".geo.yml", ".geo.yaml"]

  # Metadata describing a built-in generator kind for CLI discovery (`crystalline list`).
  record GeneratorInfo,
    kind : String,
    aliases : Array(String),
    summary : String,
    key_params : Array(String) do
    include JSON::Serializable
  end

  # Returns metadata for all built-in procedural generators.
  def self.generator_catalog : Array(GeneratorInfo)
    [
      GeneratorInfo.new(
        kind: "truss",
        aliases: ["scaffolding", "scaffold"],
        summary: "Orthogonal 3D space-frame trusses with gussets, braces, and optional catwalks",
        key_params: ["bays_x", "bays_y", "bays_z", "bay_size", "beam_radius", "damage_ratio", "brace_style", "with_gussets", "with_catwalks"]
      ),
      GeneratorInfo.new(
        kind: "tree",
        aliases: ["foliage"],
        summary: "Multi-order recursive deciduous trees, tiered whorl conifers, and splayed shrubs",
        key_params: ["style", "height", "trunk_radius", "scaffold_limbs", "max_order", "whorl_tiers", "spread", "crown_density"]
      ),
      GeneratorInfo.new(
        kind: "building",
        aliases: ["architecture"],
        summary: "Parametric buildings with gable/flat/hip roofs, polygon footprints, windows, doors, porches, and stairs",
        key_params: ["width", "depth", "stories", "story_height", "roof_style", "footprint_shape", "footprint", "with_windows", "with_door", "with_porch", "with_stairs", "with_rooftop_details"]
      ),
      GeneratorInfo.new(
        kind: "streetscape",
        aliases: ["prop", "street_prop"],
        summary: "Modular street props: lathed street lamps, bollards, benches, transit kiosks, and composite kits",
        key_params: ["part", "height", "width", "scale"]
      ),
    ]
  end

  # Strips compound recipe extensions (`.cryst.yml`, `.geo.yml`, etc.) to obtain a clean asset stem.
  def self.stem_from_path(path : String) : String
    base = File.basename(path)
    lower = base.downcase
    RECIPE_EXTENSIONS.each do |ext|
      return base[0...(base.size - ext.size)] if lower.ends_with?(ext)
    end
    File.basename(base, File.extname(base))
  end

  # Synthesizes a `Geometry::MeshDocument` from a parsed `Recipe`.
  def self.generate(recipe : Recipe) : Geometry::MeshDocument
    doc = case recipe.kind
          when "truss", "scaffolding", "scaffold"
            Generators::Truss.build(recipe)
          when "tree", "foliage"
            Generators::Tree.build(recipe)
          when "building", "architecture"
            Generators::Building.build(recipe)
          when "streetscape", "prop", "street_prop"
            Generators::Streetscape.build(recipe)
          else
            raise GeneratorError.new("Unknown crystalline generator kind '#{recipe.kind}' (expected truss, tree, building, or streetscape)")
          end
    Geometry::UvAtlas.pack_uv2!(doc, margin: recipe.uv2_margin) if recipe.emit_uv2?
    attach_fitted_physics_collider!(doc, recipe) if recipe.emit_physics?
    doc
  end

  private def self.attach_fitted_physics_collider!(doc : Geometry::MeshDocument, recipe : Recipe) : Nil
    bounds = doc.compute_bounds
    return unless bounds
    min_pt, max_pt = bounds
    center = Vec3.new(
      (min_pt.x + max_pt.x) * 0.5,
      (min_pt.y + max_pt.y) * 0.5,
      (min_pt.z + max_pt.z) * 0.5
    )
    sx = Math.max(max_pt.x - min_pt.x, 1e-4)
    sy = Math.max(max_pt.y - min_pt.y, 1e-4)
    sz = Math.max(max_pt.z - min_pt.z, 1e-4)

    resolved = if recipe.physics_shape == "auto"
                 max_xz = Math.max(sx, sz)
                 (sy > 1.5 * max_xz && (sx - sz).abs <= 0.35 * max_xz) ? "capsule" : "box"
               else
                 recipe.physics_shape
               end

    collider = case resolved
               when "sphere"
                 Geometry::PhysicsCollider.new(
                   shape_type: "sphere",
                   center: center,
                   radius: doc.compute_bounding_sphere_radius(center),
                   mass: recipe.physics_mass
                 )
               when "capsule"
                 radius = Math.max(Math.max(sx * 0.5, sz * 0.5), 1e-4)
                 cyl_height = Math.max(sy - 2.0 * radius, 1e-4)
                 Geometry::PhysicsCollider.new(
                   shape_type: "capsule",
                   center: center,
                   radius: radius,
                   height: cyl_height,
                   mass: recipe.physics_mass
                 )
               else
                 Geometry::PhysicsCollider.new(
                   shape_type: "box",
                   center: center,
                   size: Vec3.new(sx, sy, sz),
                   mass: recipe.physics_mass
                 )
               end
    doc.colliders << collider
  end

  # Loads a recipe YAML file, runs generation, and exports a binary glTF 2.0 `.glb`.
  def self.generate_file(recipe_path : String, out_path : String, seed_override : UInt64? = nil) : Geometry::MeshDocument
    recipe = Recipe.load(recipe_path, seed_override)
    doc = generate(recipe)
    GlbWriter.write(doc, out_path)
    doc
  end

  # Returns a ready-to-edit starter `*.cryst.yml` recipe for the requested generator kind.
  def self.starter_recipe_yaml(kind : String) : String
    case kind.downcase
    when "truss", "scaffolding", "scaffold"
      <<-YAML
        kind: truss
        name: TrussScaffold
        seed: 1983
        params:
          bays_x: 3
          bays_y: 4
          bays_z: 2
          bay_size: 4.0
          beam_radius: 0.14
          damage_ratio: 0.25
        YAML
    when "tree", "foliage"
      <<-YAML
        kind: tree
        name: RecursiveTree
        seed: 101
        params:
          height: 8.5
          trunk_radius: 0.26
          scaffold_limbs: 5
          max_order: 3
          spread: 0.54
          crown_density: 1.0
        YAML
    when "building", "architecture"
      <<-YAML
        kind: building
        name: ParametricBuilding
        seed: 25
        params:
          width: 7.4
          depth: 14.0
          stories: 3
          story_height: 3.1
          roof_style: gable
          eaves_overhang: 0.40
          with_porch: true
        YAML
    when "streetscape", "prop", "street_prop"
      <<-YAML
        kind: streetscape
        name: StreetLamp
        seed: 7
        params:
          part: lamp
          height: 4.6
          scale: 1.0
        YAML
    else
      raise RecipeError.new("Unknown starter recipe kind '#{kind}' (expected truss, tree, building, or streetscape)")
    end
  end
end
