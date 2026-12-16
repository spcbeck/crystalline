# crystalline

Pure-Crystal procedural 3D geometry generator for deterministic glTF 2.0 / `.glb` synthesis. Designed to run standalone via CLI or feed raw generated `.glb` assets into `geode` `cache://` staging pipelines for downstream `facet` (`bake`, `lod`, `instance`) and `luster` PBR cooking.

## Build & Test

```sh
shards build --release
crystal spec
ameba
```

The standalone binary is emitted at `bin/crystalline`.

## CLI Usage

```sh
# Inspect available generators and parameters
crystalline list --json

# Create a starter YAML recipe (truss | tree | building | streetscape)
crystalline init truss -o tower_truss.cryst.yml

# Synthesize a deterministic glTF 2.0 binary (.glb)
crystalline generate tower_truss.cryst.yml -o tower_truss.glb

# Emit a variation batch with JSON summary
crystalline generate tower_truss.cryst.yml -o dist/ --variations 3 --seed-step 10 --json

# Generate shell completions (bash | zsh | fish)
crystalline completions zsh > ~/.zfunc/_crystalline
```

## Built-In Generators (`*.cryst.yml`)

- **`truss` (`scaffolding`, `scaffold`):** Orthogonal space-frame bays (`bays_x/y/z`, `bay_size`, `beam_radius`, `damage_ratio`), `brace_style` (`cross`, `single`, `none`), `with_gussets`, and optional `with_catwalks` decks/safety rails.
- **`tree` (`foliage`):** `style: deciduous` (multi-order recursive branching), `style: conifer` (tiered whorl boughs & conical taper), and `style: shrub` (multi-stem splayed canopy).
- **`building` (`architecture`):** Rectangular `gable`, `flat`, or `hip` roofs, framed `with_windows` & `with_door`, rooftop chimneys/HVAC accents (`with_rooftop_details`), ear-clipped concave `footprint_shape: l_shape | u_shape` or custom `footprint: [[x, z], ...]`, porches, and grounded stairs (`with_stairs`).
- **`streetscape` (`prop`, `street_prop`):** Lathed & sculpted urban props via `part: lamp | bollard | bench | kiosk | kit` with PBR metals, wood, glazing, and emissive lantern accents.

## Example Recipes

```yaml
kind: building
name: CornerTownhouse
seed: 25
variations: 1
params:
  width: 8.0
  depth: 12.0
  stories: 3
  roof_style: hip
  with_windows: true
  with_door: true
  with_porch: true
```

## Benchmarks & Ecosystem Comparison

Measured on macOS (`Darwin 25.6.0 arm64`, Apple M5, median of 5 timed runs after 1 warmup) against triangle-matched procedural generators in `@gltf-transform/core` (Node.js v26.8.1), `trimesh` 5.2.4 + `NumPy` (Python 3.13), and headless `Blender` 5.3.0 (`bpy`/`bmesh`):

| Workload | `crystalline` | Competitor Baseline(s) | Result |
| :--- | ---: | :--- | :--- |
| **Space-Frame Truss** (`4,344–4,416` tris → `.glb`) | **4.5 ms** (`--no-uv2`, `5.1 MB` RSS)<br>**6.5 ms** (with UV2 atlas) | `@gltf-transform/core`: 33.4 ms (`69.5 MB`) · `trimesh`: 127.1 ms · `Blender 5.3`: 667.9 ms | **5.1×–7.4×** faster than Node, **19.6×–28.2×** faster than Python, **103×–148×** faster than Blender |
| **3-Story Building** (`2,364–2,754` tris → `.glb`) | **4.9 ms** (`--no-uv2`, `4.6 MB` RSS)<br>**6.1 ms** (with UV2 atlas) | `@gltf-transform/core`: 31.3 ms (`66.8 MB`) · `trimesh`: 104.5 ms · `Blender 5.3`: 553.1 ms | **5.1×–6.4×** faster than Node, **17.1×–21.3×** faster than Python, **91×–113×** faster than Blender |
| **Amortized 20-Variation Batch** (`87k–94k` total tris, single process) | **17.9 ms** (`--no-uv2`, `7.2 MB` RSS)<br>**48.9 ms** (with UV2 atlas) | `@gltf-transform/core`: 67.1 ms (`101.6 MB`) · `trimesh`: 953.6 ms · `Blender 5.3`: 2,948.6 ms (`261.5 MB`) | **1.4×–3.7×** faster than Node (**9×–14× lower RSS**), **19.5×–53×** faster than Python, **60×–165×** faster than Blender |
| **Install Footprint** | **984 KB** (single binary) | `Blender.app`: 953 MB · Python `trimesh` venv: 44 MB · `@gltf-transform`: 6.6 MB (+ Node) | Sub-1 MB standalone binary with zero runtime dependencies |

See [`benchmarks/README.md`](benchmarks/README.md) for the cross-ecosystem feature matrix, triangle/size breakdowns across all 4 archetypes, fairness disclosures, and reproduction steps.

## Geode Integration (`crystalline.geo`)

`crystalline` exports standard glTF 2.0 `.glb` meshes consumed in-process by `geode`'s `crystalline.geo` provider (matching `**/*.cryst.yml`, `**/*.cryst.yaml`, `**/*.geo.yml`, `**/*.geo.yaml`), pairing cleanly with multi-wave `geode` DAGs:

```yaml
pipelines:
  - name: raw_scaffolds
    provider: crystalline.geo
    source: recipes/scaffolds
    output: cache://raw_scaffolds
    options:
      variations: 3
      seed_step: 10
  - name: cooked_scaffolds
    provider: facet.3d
    depends_on: [raw_scaffolds]
    source: cache://raw_scaffolds
    output: assets/models/scaffolds
    options:
      bake_maps: [ao, curvature]
      lod_tiers: "0.5,0.25"
```
