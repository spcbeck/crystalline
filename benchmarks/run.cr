require "file_utils"
require "json"
require "option_parser"
require "process"

struct CrystallineBenchResult
  include JSON::Serializable

  property workload : String
  property tool : String
  property mode : String
  property runs : Int32
  property median_ms : Float64
  property min_ms : Float64
  property max_ms : Float64
  property peak_rss_mb : Float64
  property output_bytes : Int64
  property glb_count : Int32
  property triangles : Int64
  property notes : String

  def initialize(
    @workload : String,
    @tool : String,
    @mode : String,
    @runs : Int32,
    @median_ms : Float64,
    @min_ms : Float64,
    @max_ms : Float64,
    @peak_rss_mb : Float64,
    @output_bytes : Int64,
    @glb_count : Int32,
    @triangles : Int64,
    @notes : String,
  )
  end
end

struct CrystallineBenchReport
  include JSON::Serializable

  property generated_at : String
  property host_os : String
  property cpu : String
  property cpu_cores : Int32
  property crystalline_version : String
  property runs_per_case : Int32
  property results : Array(CrystallineBenchResult)

  def initialize(
    @generated_at : String,
    @host_os : String,
    @cpu : String,
    @cpu_cores : Int32,
    @crystalline_version : String,
    @runs_per_case : Int32,
    @results : Array(CrystallineBenchResult),
  )
  end
end

module CrystallineBench
  def self.detect_cpu : String
    {% if flag?(:darwin) %}
      out = `sysctl -n machdep.cpu.brand_string 2>/dev/null`.strip
      out.empty? ? "Apple Silicon" : out
    {% else %}
      "Unknown CPU"
    {% end %}
  end

  def self.find_python_with_trimesh : String?
    candidates = [
      ENV["CRYSTALLINE_PYTHON"]?,
      "/tmp/crystalline-bench/venv/bin/python",
      File.expand_path("../../facet/bench/.tools/venv/bin/python", __DIR__),
      Process.find_executable("python3"),
    ].compact

    candidates.each do |py|
      next unless File::Info.executable?(py)
      status = Process.run(py, ["-c", "import trimesh, numpy"], output: Process::Redirect::Close, error: Process::Redirect::Close)
      return py if status.success?
    end
    nil
  end

  def self.find_node_with_gltf_transform : {String, String?}?
    node = Process.find_executable("node")
    return nil unless node
    node_paths = [
      ENV["NODE_PATH"]?,
      File.expand_path("../../facet/bench/.tools/node/node_modules", __DIR__),
    ].compact

    node_paths.each do |np|
      next unless Dir.exists?(np)
      env = {"NODE_PATH" => np}
      status = Process.run(node, ["-e", "require('@gltf-transform/core')"], env: env, output: Process::Redirect::Close, error: Process::Redirect::Close)
      return {node, np} if status.success?
    end

    status = Process.run(node, ["-e", "require('@gltf-transform/core')"], output: Process::Redirect::Close, error: Process::Redirect::Close)
    return {node, nil} if status.success?
    nil
  end

  def self.glb_triangles(path : String) : Int64
    File.open(path, "rb") do |f|
      header = Bytes.new(12)
      f.read_fully(header)
      magic = String.new(header[0, 4])
      raise "Invalid GLB header in #{path}" unless magic == "glTF"
      chunk_hdr = Bytes.new(8)
      f.read_fully(chunk_hdr)
      json_len = IO::ByteFormat::LittleEndian.decode(UInt32, chunk_hdr[0, 4])
      json_bytes = Bytes.new(json_len)
      f.read_fully(json_bytes)
      doc = JSON.parse(String.new(json_bytes))
      accessors = doc["accessors"]?.try(&.as_a) || return 0_i64
      meshes = doc["meshes"]?.try(&.as_a) || return 0_i64
      tris = 0_i64
      meshes.each do |mesh|
        mesh["primitives"]?.try(&.as_a).try(&.each do |prim|
          mode = prim["mode"]?.try(&.as_i) || 4
          next unless mode == 4
          if idx_acc = prim["indices"]?.try(&.as_i)
            cnt = accessors[idx_acc]?.try(&.["count"]?.try(&.as_i64)) || 0_i64
            tris += cnt // 3
          elsif pos_acc = prim["attributes"]?.try(&.["POSITION"]?.try(&.as_i))
            cnt = accessors[pos_acc]?.try(&.["count"]?.try(&.as_i64)) || 0_i64
            tris += cnt // 3
          end
        end)
      end
      tris
    end
  end

  def self.verify_glb_output(path : String) : {Int64, Int32, Int64}
    if File.file?(path)
      tris = glb_triangles(path)
      return {File.size(path).to_i64, 1, tris}
    end
    raise "Missing output path #{path}" unless Dir.exists?(path)
    glbs = Dir.glob(File.join(path, "*.glb"))
    raise "No GLB files generated in #{path}" if glbs.empty?
    total = 0_i64
    total_tris = 0_i64
    glbs.each do |g|
      total_tris += glb_triangles(g)
      total += File.size(g).to_i64
    end
    {total, glbs.size, total_tris}
  end

  def self.run_timed(cmd : String, args : Array(String), env : Hash(String, String)? = nil) : {Float64, Float64}
    t0 = Time.instant
    stderr = IO::Memory.new
    stdout = IO::Memory.new
    status = Process.run("/usr/bin/time", ["-l", cmd] + args, env: env, output: stdout, error: stderr)
    elapsed_ms = (Time.instant - t0).total_milliseconds
    unless status.success?
      raise "Command failed (#{status.exit_code}): #{cmd} #{args.join(" ")}\n#{stderr}"
    end
    rss_bytes = 0_i64
    stderr.to_s.each_line do |line|
      if line =~ /^\s*(\d+)\s+maximum resident set size/
        rss_bytes = $1.to_i64
        break
      end
    end
    {elapsed_ms, rss_bytes.to_f64 / (1024.0 * 1024.0)}
  end

  def self.measure(
    workload : String,
    tool : String,
    mode : String,
    warmup : Int32,
    runs : Int32,
    output_path : String,
    env : Hash(String, String)? = nil,
    notes : String = "",
    &block : -> {String, Array(String)}
  ) : CrystallineBenchResult
    times = [] of Float64
    rss_vals = [] of Float64
    (warmup + runs).times do |i|
      is_warmup = i < warmup
      cmd, args = block.call
      elapsed_ms, rss_mb = run_timed(cmd, args, env)
      unless is_warmup
        times << elapsed_ms
        rss_vals << rss_mb
      end
    end
    sorted = times.sort
    median_ms = sorted[sorted.size // 2]
    peak_rss = rss_vals.max
    out_bytes, glb_count, tris = verify_glb_output(output_path)
    puts "  [#{workload}] #{tool} (#{mode}): #{median_ms.round(1)} ms (min #{sorted.first.round(1)}, max #{sorted.last.round(1)}), #{peak_rss.round(1)} MB RSS, #{glb_count} GLB, #{tris} tris (#{(out_bytes / 1024.0).round(1)} KB)"
    CrystallineBenchResult.new(
      workload: workload,
      tool: tool,
      mode: mode,
      runs: runs,
      median_ms: median_ms.round(2),
      min_ms: sorted.first.round(2),
      max_ms: sorted.last.round(2),
      peak_rss_mb: peak_rss.round(2),
      output_bytes: out_bytes,
      glb_count: glb_count,
      triangles: tris,
      notes: notes
    )
  end
end

bench_dir = ENV["CRYSTALLINE_BENCH_DIR"]? || "/tmp/crystalline-bench"
crystalline_bin = File.expand_path("../bin/crystalline", __DIR__)
adapters_dir = File.expand_path("adapters", __DIR__)
warmup = 1
runs = 5

OptionParser.parse do |parser|
  parser.banner = "Usage: crystalline_bench [options]"
  parser.on("--bench-dir DIR", "Scratch/recipes directory") { |v| bench_dir = v }
  parser.on("--crystalline PATH", "Path to crystalline binary") { |v| crystalline_bin = v }
  parser.on("--warmup N", "Warmup runs (default 1)") { |v| warmup = v.to_i }
  parser.on("--runs N", "Timed runs (default 5)") { |v| runs = v.to_i }
end

raise "crystalline binary not found at #{crystalline_bin}" unless File::Info.executable?(crystalline_bin)

recipes_dir = File.join(bench_dir, "recipes")
work_dir = File.join(bench_dir, "work")
FileUtils.rm_rf(recipes_dir) if Dir.exists?(recipes_dir)
FileUtils.rm_rf(work_dir) if Dir.exists?(work_dir)
FileUtils.mkdir_p(recipes_dir)
FileUtils.mkdir_p(work_dir)

truss_recipe = File.join(recipes_dir, "truss_4x3x4.cryst.yml")
File.write(truss_recipe, <<-YAML)
kind: truss
name: BenchTruss
seed: 1983
params:
  bays_x: 4
  bays_y: 3
  bays_z: 4
  bay_size: 4.0
  beam_radius: 0.14
  damage_ratio: 0.15
  brace_style: cross
  with_gussets: true
  with_catwalks: true
YAML

building_recipe = File.join(recipes_dir, "building_3f.cryst.yml")
File.write(building_recipe, <<-YAML)
kind: building
name: BenchBuilding
seed: 25
params:
  width: 10.0
  depth: 12.0
  stories: 3
  story_height: 3.2
  roof_style: hip
  with_windows: true
  with_door: true
  with_porch: true
  with_stairs: true
  with_rooftop_details: true
YAML

tree_recipe = File.join(recipes_dir, "tree.cryst.yml")
File.write(tree_recipe, <<-YAML)
kind: tree
name: BenchTree
seed: 101
params:
  style: deciduous
  height: 7.5
  trunk_radius: 0.35
  scaffold_limbs: 4
  max_order: 3
YAML

street_recipe = File.join(recipes_dir, "streetscape.cryst.yml")
File.write(street_recipe, <<-YAML)
kind: streetscape
name: BenchStreet
seed: 7
params:
  part: lamp
  height: 4.5
YAML

blender_bin = Process.find_executable("blender")
py_trimesh = CrystallineBench.find_python_with_trimesh
node_gt = CrystallineBench.find_node_with_gltf_transform

blender_adapter = File.join(adapters_dir, "blender_gen.py")
trimesh_adapter = File.join(adapters_dir, "trimesh_gen.py")
gt_adapter = File.join(adapters_dir, "gltf_transform_gen.mjs")

cryst_ver = `#{crystalline_bin} --version`.strip
puts "Running crystalline benchmarks (#{cryst_ver}, warmup=#{warmup}, runs=#{runs})..."

results = [] of CrystallineBenchResult

# C1: Space-Frame Truss 4x3x4 -> GLB
c1_cryst_uv2 = File.join(work_dir, "c1_cryst_uv2.glb")
results << CrystallineBench.measure("C1 Truss (4x3x4 bays)", "crystalline", "default (with UV2 atlas)", warmup, runs, c1_cryst_uv2, notes: "Includes non-overlapping TEXCOORD_1 bake UVs + box physics collider") do
  File.delete?(c1_cryst_uv2)
  {crystalline_bin, ["generate", truss_recipe, "-o", c1_cryst_uv2]}
end

c1_cryst_nouv2 = File.join(work_dir, "c1_cryst_nouv2.glb")
results << CrystallineBench.measure("C1 Truss (4x3x4 bays)", "crystalline", "--no-uv2", warmup, runs, c1_cryst_nouv2, notes: "Skips UV2 bake atlas packing") do
  File.delete?(c1_cryst_nouv2)
  {crystalline_bin, ["generate", truss_recipe, "--no-uv2", "-o", c1_cryst_nouv2]}
end

if gt = node_gt
  node_cmd, np = gt
  env = np ? {"NODE_PATH" => np} : nil
  c1_gt = File.join(work_dir, "c1_gt.glb")
  results << CrystallineBench.measure("C1 Truss (4x3x4 bays)", "@gltf-transform/core", "Node.js", warmup, runs, c1_gt, env: env) do
    File.delete?(c1_gt)
    {node_cmd, [gt_adapter, "truss", c1_gt, "1", "1983"]}
  end
end

if py = py_trimesh
  py_cmd = py
  c1_tm = File.join(work_dir, "c1_tm.glb")
  results << CrystallineBench.measure("C1 Truss (4x3x4 bays)", "trimesh", "Python + NumPy", warmup, runs, c1_tm) do
    File.delete?(c1_tm)
    {py_cmd, [trimesh_adapter, "truss", c1_tm, "1", "1983"]}
  end
end

if bl = blender_bin
  bl_cmd = bl
  c1_bl = File.join(work_dir, "c1_bl.glb")
  results << CrystallineBench.measure("C1 Truss (4x3x4 bays)", "Blender 5.3", "headless bpy/bmesh", warmup, runs, c1_bl, notes: "Includes headless Blender startup per invocation") do
    File.delete?(c1_bl)
    {bl_cmd, ["-b", "--factory-startup", "--python", blender_adapter, "--", "truss", c1_bl, "1", "1983"]}
  end
end

# C2: 3-Story Building -> GLB
c2_cryst = File.join(work_dir, "c2_cryst.glb")
results << CrystallineBench.measure("C2 Building (3-story)", "crystalline", "default (with UV2 atlas)", warmup, runs, c2_cryst) do
  File.delete?(c2_cryst)
  {crystalline_bin, ["generate", building_recipe, "-o", c2_cryst]}
end

c2_cryst_nouv2 = File.join(work_dir, "c2_cryst_nouv2.glb")
results << CrystallineBench.measure("C2 Building (3-story)", "crystalline", "--no-uv2", warmup, runs, c2_cryst_nouv2) do
  File.delete?(c2_cryst_nouv2)
  {crystalline_bin, ["generate", building_recipe, "--no-uv2", "-o", c2_cryst_nouv2]}
end

if gt = node_gt
  node_cmd, np = gt
  env = np ? {"NODE_PATH" => np} : nil
  c2_gt = File.join(work_dir, "c2_gt.glb")
  results << CrystallineBench.measure("C2 Building (3-story)", "@gltf-transform/core", "Node.js", warmup, runs, c2_gt, env: env) do
    File.delete?(c2_gt)
    {node_cmd, [gt_adapter, "building", c2_gt, "1", "25"]}
  end
end

if py = py_trimesh
  py_cmd = py
  c2_tm = File.join(work_dir, "c2_tm.glb")
  results << CrystallineBench.measure("C2 Building (3-story)", "trimesh", "Python + NumPy", warmup, runs, c2_tm) do
    File.delete?(c2_tm)
    {py_cmd, [trimesh_adapter, "building", c2_tm, "1", "25"]}
  end
end

if bl = blender_bin
  bl_cmd = bl
  c2_bl = File.join(work_dir, "c2_bl.glb")
  results << CrystallineBench.measure("C2 Building (3-story)", "Blender 5.3", "headless bpy/bmesh", warmup, runs, c2_bl, notes: "Includes headless Blender startup per invocation") do
    File.delete?(c2_bl)
    {bl_cmd, ["-b", "--factory-startup", "--python", blender_adapter, "--", "building", c2_bl, "1", "25"]}
  end
end

# C3: 20 Variations Batch in single process
c3_cryst = File.join(work_dir, "c3_cryst")
results << CrystallineBench.measure("C3 Batch 20 Variations (truss)", "crystalline", "--variations 20", warmup, runs, c3_cryst) do
  FileUtils.rm_rf(c3_cryst)
  {crystalline_bin, ["generate", truss_recipe, "--variations", "20", "-o", c3_cryst]}
end

c3_cryst_nouv2 = File.join(work_dir, "c3_cryst_nouv2")
results << CrystallineBench.measure("C3 Batch 20 Variations (truss)", "crystalline", "--variations 20 --no-uv2", warmup, runs, c3_cryst_nouv2) do
  FileUtils.rm_rf(c3_cryst_nouv2)
  {crystalline_bin, ["generate", truss_recipe, "--variations", "20", "--no-uv2", "-o", c3_cryst_nouv2]}
end

if gt = node_gt
  node_cmd, np = gt
  env = np ? {"NODE_PATH" => np} : nil
  c3_gt = File.join(work_dir, "c3_gt")
  results << CrystallineBench.measure("C3 Batch 20 Variations (truss)", "@gltf-transform/core", "single Node process", warmup, runs, c3_gt, env: env) do
    FileUtils.rm_rf(c3_gt)
    {node_cmd, [gt_adapter, "truss", c3_gt, "20", "1983"]}
  end
end

if py = py_trimesh
  py_cmd = py
  c3_tm = File.join(work_dir, "c3_tm")
  results << CrystallineBench.measure("C3 Batch 20 Variations (truss)", "trimesh", "single Python process", warmup, runs, c3_tm) do
    FileUtils.rm_rf(c3_tm)
    {py_cmd, [trimesh_adapter, "truss", c3_tm, "20", "1983"]}
  end
end

if bl = blender_bin
  bl_cmd = bl
  c3_bl = File.join(work_dir, "c3_bl")
  results << CrystallineBench.measure("C3 Batch 20 Variations (truss)", "Blender 5.3", "single headless session", warmup, runs, c3_bl, notes: "Amortizes Blender startup across 20 exports") do
    FileUtils.rm_rf(c3_bl)
    {bl_cmd, ["-b", "--factory-startup", "--python", blender_adapter, "--", "truss", c3_bl, "20", "1983"]}
  end
end

# C4: Showcase all 4 built-in generators (crystalline)
[
  {"truss", truss_recipe},
  {"building", building_recipe},
  {"tree", tree_recipe},
  {"streetscape", street_recipe},
].each do |kind, recipe|
  out_glb = File.join(work_dir, "c4_#{kind}.glb")
  r_path = recipe
  results << CrystallineBench.measure("C4 Built-in Archetypes", "crystalline", kind, warmup, runs, out_glb) do
    File.delete?(out_glb)
    {crystalline_bin, ["generate", r_path, "-o", out_glb]}
  end
end

report = CrystallineBenchReport.new(
  generated_at: Time.utc.to_s("%Y-%m-%dT%H:%M:%SZ"),
  host_os: `uname -srm`.strip,
  cpu: CrystallineBench.detect_cpu,
  cpu_cores: System.cpu_count.to_i32,
  crystalline_version: cryst_ver,
  runs_per_case: runs,
  results: results
)

out_json = File.join(bench_dir, "results.json")
File.write(out_json, report.to_pretty_json)
puts "Saved results to #{out_json}"
