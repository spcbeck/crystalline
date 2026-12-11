# Changelog

All notable changes to `crystalline` are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.2.1] - 2026-12-10

### Fixed
- **Ameba compliance (`Crystalline::Geometry::UvAtlas`):** Renamed `(ea, eb)` block parameters to `(edge_a, edge_b)` to satisfy `Naming/BlockParameterName` in CI.

## [0.2.0] - 2026-12-10

### Added
- **Non-overlapping `TEXCOORD_1` UV2 lightmap/bake atlas (`Crystalline::Geometry::UvAtlas.pack_uv2!`):** Automatically groups planar connected mesh islands and deterministically shelf-packs non-overlapping UV2 coordinates into `[0, 1]` across all materials for clean surface baking (`facet bake --uv-set 1`) and lightmapping.
- **Recipe & CLI controls:** Added `emit_uv2` (default `true`) and `uv2_margin` (default `0.004`) recipe/override fields, plus `--no-uv2` and `--uv2-margin` flags in `crystalline` CLI, help text, and shell completions.

### Fixed
- **Atomic GLB output (`Crystalline::GlbWriter`):** Ensures parent output directories exist (`mkdir_p`) and writes via temp file + atomic rename.

## [0.1.0] - 2026-12-10

### Added
- Initial `crystalline` repository scaffold with zero runtime dependencies and typed `Crystalline::Error` hierarchy (`RecipeError`, `GeneratorError`, `ExportError`).
- `Crystalline::Geometry`: `Vec2`/`Vec3`/SplitMix64 math utilities, `MeshDocument`, `Polygon` ear-clipping triangulator, and `PrimitiveBuilder` (`add_box`, `add_box_uv`, `add_oriented_box`, `add_cylinder_y`, parallel-transport Catmull-Rom `add_swept_tube`, `add_lathe`, `add_extruded_polygon`, `add_stairs`, and `recompute_smooth_normals!`).
- `Crystalline::GlbWriter`: self-contained binary glTF 2.0 (`.glb`) writer with exact accessor `min`/`max` bounds, 4-byte aligned buffer views, and PBR metallic-roughness + emissive materials.
- `Crystalline::Generators`:
  - `truss`: seed-deterministic 3D space-frame bays with `brace_style` (`cross`/`single`/`none`), corner gussets, and optional `with_catwalks` decks/railings.
  - `tree`: `deciduous` (multi-order recursive branching), `conifer` (tiered whorl boughs), and `shrub` (splayed multi-stem foliage).
  - `building`: rectangular (`gable`, `flat`, `hip`) and ear-clipped concave polygon (`l_shape`, `u_shape`, custom `footprint`) architecture with framed windows, front entrance doors, rooftop details, porches, and grounded stairs.
  - `streetscape`: lathed and sculpted props (`lamp`, `bollard`, `bench`, `kiosk`, and composite `kit`).
- `Crystalline::Recipe`: declarative `*.cryst.yml` / `*.geo.yml` loader with `variations`, `output`, `polygon_param`, and non-mutating `with_overrides`.
- CLI entrypoint (`init`, `generate`/`gen`, `list`, `completions`, `--seed`, `--variations`, `--seed-step`, `--json`, `-v`, `-h`), GitHub Actions CI workflow, and unit/CLI Crystal specs.
