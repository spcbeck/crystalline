# crystalline

Pure-Crystal procedural 3D geometry generator for deterministic glTF 2.0 / `.glb` synthesis. Designed to run standalone via CLI or feed raw generated `.glb` assets into `geode` `cache://` staging pipelines for downstream `facet` (`bake`, `lod`, `instance`) and `luster` PBR cooking.

## Build & Test

```sh
shards build --release -Dexecution_context
crystal spec -Dexecution_context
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
