# `crystalline` Cross-Ecosystem Comparison & Benchmarks

This directory contains a cross-ecosystem feature comparison and a reproducible benchmark suite comparing **`crystalline` (Crystal)** against procedural 3D / glTF synthesis tools from **TypeScript/Node.js** (`@gltf-transform/core`), **Python** (`trimesh` + `NumPy`), and **C/C++ DCC** (`Blender 5.3` headless `bpy`/`bmesh`).

---

## 1. Cross-Ecosystem Feature Comparison

| Feature | `crystalline` (Crystal 0.3.0) | `Blender` (`bpy` / Geometry Nodes) | `trimesh` + `NumPy` (Python) | `@gltf-transform/core` (JS/TS) | `OpenSCAD` (C++) |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **Zero-runtime single binary** | Yes (**984 KB**) | No (~953 MB app) | No (Python + venv ~44 MB) | No (Node + `node_modules`) | Desktop app / CLI |
| **Declarative YAML recipe generators** (`truss`, `tree`, `building`, `streetscape`) | Yes (`*.cryst.yml`) | No (Python scripts) | No (Python scripts) | No (JS/TS scripts) | `.scad` CSG scripts |
| **Seeded deterministic `--variations N` batches** | Yes (built-in) | Custom script | Custom script | Custom script | Custom script |
| **Auto-packed non-overlapping `TEXCOORD_1` bake UVs** | Yes (default on) | Manual Smart UV Project | No (`xatlas` extra) | No | No |
| **Fitted physics collider metadata** (`box`/`sphere`/`capsule`) | Yes (built-in) | Manual empties/extras | No | No | No |
| **Direct binary `.glb` export** | Yes (native) | Yes (`export_scene.gltf`) | Yes (`mesh.export`) | Yes (`NodeIO`) | No (STL/3MF/OBJ) |
| **Native `geode` `cache://` DAG integration** | Yes (`crystalline.geo`) | Subprocess | Subprocess | Subprocess | Subprocess |

---

## 2. Benchmark Environment & Methodology

* **Host:** `Darwin 25.6.0 arm64` — **Apple M5** (10 CPU cores)
* **Tools Benchmarked:**
  * **`crystalline` (`0.3.0`)** — compiled with `shards build --release` (`984 KB` binary)
  * **`@gltf-transform/core`** — Node.js `v26.8.1` (`benchmarks/adapters/gltf_transform_gen.mjs`)
  * **`trimesh` (`5.2.4`) + `NumPy` (`2.5.5`)** — Python `3.13` (`benchmarks/adapters/trimesh_gen.py`)
  * **`Blender` (`5.3.0`)** — headless `blender -b --factory-startup --python` (`benchmarks/adapters/blender_gen.py`)
* **Protocol:** 1 warmup run + 5 measured runs per workload; median wall-clock time via `Time.instant`, peak resident set size (**Peak RSS**) via `/usr/bin/time -l`. All `.glb` outputs are verified for valid `glTF` binary headers and triangle counts parsed directly from the GLB JSON chunk. Recipes and outputs live in `/tmp/crystalline-bench` (override via `CRYSTALLINE_BENCH_DIR`).
* **Fairness disclosures:**
  * All competitor adapters emit equivalent `TEXCOORD_0` UV coordinates, PBR materials (`Blender` and `@gltf-transform/core`), and comparable triangle budgets (`4,344–4,416` tris on `truss`; `2,364–2,754` tris on `building`).
  * `crystalline` additionally generates multi-material PBR slots, **auto-packed `TEXCOORD_1` lightmap/bake UVs** (unless `--no-uv2`), and **fitted physics collider metadata**, which the competitor adapters omit.
  * In C1 and C2, `Blender 5.3` pays full headless DCC startup per invocation; in **C3 (20-variation batch)**, Blender, `trimesh`, and `@gltf-transform/core` all run all 20 variations inside a **single process**, amortizing startup overhead fairly.

---

## 3. Measured Results

### C1: Space-Frame Truss (`4×3×4` bays, perimeter cross-bracing, gussets & catwalk handrails → `.glb`)

| Tool | Mode | Median Time | Min – Max | Peak RSS | Triangles | GLB Size |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| **`crystalline`** | `--no-uv2` | **4.5 ms** | 4.4 – 4.7 ms | **5.1 MB** | 4,416 | 327.4 KB |
| **`crystalline`** | default *(with `TEXCOORD_1` UV2 atlas)* | **6.5 ms** | 6.1 – 6.8 ms | 8.3 MB | 4,416 | 408.7 KB |
| `@gltf-transform/core` | Node.js | 33.4 ms | 32.3 – 35.1 ms | 69.5 MB | 4,368 | 325.3 KB |
| `trimesh` | Python + NumPy | 127.1 ms | 126.3 – 129.6 ms | 51.4 MB | 4,344 | 108.9 KB |
| `Blender 5.3` | headless `bpy`/`bmesh` | 667.9 ms | 626.4 – 725.5 ms | 252.6 MB | 4,344 | 300.0 KB |

### C2: Multi-Story Building (`3` stories, framed windows on 4 facades, hip roof, porch & stairs → `.glb`)

| Tool | Mode | Median Time | Min – Max | Peak RSS | Triangles | GLB Size |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| **`crystalline`** | `--no-uv2` | **4.9 ms** | 4.7 – 5.3 ms | **4.6 MB** | 2,754 | 210.1 KB |
| **`crystalline`** | default *(with `TEXCOORD_1` UV2 atlas)* | **6.1 ms** | 5.8 – 6.9 ms | 6.6 MB | 2,754 | 254.0 KB |
| `@gltf-transform/core` | Node.js | 31.3 ms | 30.5 – 41.3 ms | 66.8 MB | 2,364 | 176.5 KB |
| `trimesh` | Python + NumPy | 104.5 ms | 102.4 – 112.1 ms | 49.8 MB | 2,364 | 59.8 KB |
| `Blender 5.3` | headless `bpy`/`bmesh` | 553.1 ms | 547.6 – 574.6 ms | 249.5 MB | 2,364 | 166.3 KB |

### C3: Amortized 20-Variation Batch (`20` seeded `truss` `.glb` files in a single process)

| Tool | Mode | Median Time | Min – Max | Peak RSS | Total Triangles | Total Output (20 GLBs) |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| **`crystalline`** | `--variations 20 --no-uv2` | **17.9 ms** | 17.9 – 18.4 ms | **7.2 MB** | 93,612 | 6,929.7 KB |
| **`crystalline`** | `--variations 20` *(with UV2 atlas)* | **48.9 ms** | 48.1 – 50.6 ms | 11.1 MB | 93,612 | 8,678.0 KB |
| `@gltf-transform/core` | single Node.js process | 67.1 ms | 60.6 – 92.9 ms | 101.6 MB | 87,216 | 6,494.9 KB |
| `trimesh` | single Python process | 953.6 ms | 931.3 – 1,022.4 ms | 64.5 MB | 87,180 | 2,184.8 KB |
| `Blender 5.3` | single headless `bpy` session | 2,948.6 ms | 2,939.5 – 3,017.1 ms | 261.5 MB | 87,180 | 6,021.0 KB |

### C4: All 4 Built-In Generator Archetypes (`crystalline` default with UV2) & Footprint

| Archetype / Metric | Median Time | Min – Max | Peak RSS | Triangles | GLB Size |
| :--- | ---: | ---: | ---: | ---: | ---: |
| `truss` (`4×3×4` bays, gussets & catwalks) | **7.0 ms** | 6.9 – 7.4 ms | 8.1 MB | 4,416 | 408.7 KB |
| `building` (`3`-story hip roof, windows, porch, stairs) | **5.9 ms** | 5.5 – 6.3 ms | 6.6 MB | 2,754 | 254.0 KB |
| `tree` (order-3 recursive deciduous) | **5.4 ms** | 5.2 – 5.6 ms | 5.6 MB | 1,507 | 194.6 KB |
| `streetscape` (lathed street lamp) | **4.6 ms** | 4.3 – 4.7 ms | 4.2 MB | 406 | 44.0 KB |

* **Install footprint:** `bin/crystalline` is **984 KB** standalone, compared to **953 MB** for `Blender.app`, **44 MB** for the Python `trimesh` + `NumPy` venv, and **6.6 MB** for `@gltf-transform` (+ Node.js runtime).

---

## 4. Reproducing the Benchmarks

```sh
# 1. Build crystalline release binary
shards build --release

# 2. Ensure optional competitors are available on PATH / NODE_PATH (Blender, trimesh, @gltf-transform/core)
# 3. Compile and run the benchmark harness (writes results to /tmp/crystalline-bench/results.json)
crystal build --release benchmarks/run.cr -o /tmp/crystalline-bench/bench_runner
/tmp/crystalline-bench/bench_runner --runs 5
```
