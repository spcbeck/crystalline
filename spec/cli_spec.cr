require "./spec_helper"

describe Crystalline::CLI do
  it "prints version and help cleanly" do
    out_io = IO::Memory.new
    err = IO::Memory.new
    Crystalline::CLI.run(["--version"], out_io, err).should eq(0)
    out_io.to_s.should contain(Crystalline::VERSION)

    help = IO::Memory.new
    Crystalline::CLI.run(["--help"], help, err).should eq(0)
    help.to_s.should contain("crystalline")
    help.to_s.should contain("generate")
  end

  it "initializes a recipe YAML and synthesizes a GLB with seed override" do
    with_temp_dir do |dir|
      recipe_path = File.join(dir, "truss.cryst.yml")
      glb_a = File.join(dir, "truss_a.glb")
      glb_b = File.join(dir, "truss_b.glb")
      out_io = IO::Memory.new
      err = IO::Memory.new

      Crystalline::CLI.run(["init", "truss", "-o", recipe_path], out_io, err).should eq(0)
      File.exists?(recipe_path).should be_true

      Crystalline::CLI.run(["generate", recipe_path, "-o", glb_a, "--seed", "101"], out_io, err).should eq(0)
      Crystalline::CLI.run(["generate", recipe_path, "-o", glb_b, "--seed", "202"], out_io, err).should eq(0)
      File.size(glb_a).should be > 100
      File.read(glb_a).should_not eq(File.read(glb_b))
    end
  end

  it "returns exit code 1 on unknown commands or invalid recipe kind" do
    out_io = IO::Memory.new
    err = IO::Memory.new
    Crystalline::CLI.run(["nope"], out_io, err).should eq(1)
    err.to_s.should contain("unknown command")

    with_temp_dir do |dir|
      bad_recipe = File.join(dir, "bad.cryst.yml")
      File.write(bad_recipe, "kind: spaceship\nname: Bad\n")
      err_bad = IO::Memory.new
      Crystalline::CLI.run(["generate", bad_recipe, "-o", File.join(dir, "bad.glb")], out_io, err_bad).should eq(1)
      err_bad.to_s.should contain("Unknown crystalline generator kind")
    end
  end

  it "generates multi-variation batches, strips compound extensions, and emits structured JSON" do
    with_temp_dir do |dir|
      recipe_path = File.join(dir, "scaffold.cryst.yml")
      Crystalline::CLI.run(["init", "truss", "-o", recipe_path], IO::Memory.new, IO::Memory.new).should eq(0)

      # Compound stem stripping when -o omitted
      Crystalline.stem_from_path(recipe_path).should eq("scaffold")

      out_dir = File.join(dir, "out")
      out_io = IO::Memory.new
      err_io = IO::Memory.new
      rc = Crystalline::CLI.run(
        ["generate", recipe_path, "-o", out_dir, "--variations", "3", "--seed-step", "10", "--json"],
        out_io,
        err_io
      )
      rc.should eq(0)
      err_io.to_s.should be_empty

      payload = JSON.parse(out_io.to_s)
      payload["variations"].as_i.should eq(3)
      outputs = payload["outputs"].as_a
      outputs.size.should eq(3)
      outputs[0]["seed"].as_i64.should eq(1983_i64)
      outputs[1]["seed"].as_i64.should eq(1993_i64)
      outputs[2]["seed"].as_i64.should eq(2003_i64)

      outputs.each_with_index do |entry, idx|
        p = entry["output"].as_s
        p.should end_with("scaffold_v0#{idx + 1}.glb")
        File.file?(p).should be_true
      end
      File.read(outputs[0]["output"].as_s).should_not eq(File.read(outputs[1]["output"].as_s))
    end
  end

  it "supports list --json, completions bash/zsh/fish, and init streetscape" do
    list_out = IO::Memory.new
    list_err = IO::Memory.new
    Crystalline::CLI.run(["list", "--json"], list_out, list_err).should eq(0)
    list_err.to_s.should be_empty
    parsed = JSON.parse(list_out.to_s)
    kinds = parsed["generators"].as_a.map(&.["kind"].as_s)
    kinds.should eq(["truss", "tree", "building", "streetscape"])

    {"bash", "zsh", "fish"}.each do |shell|
      comp_out = IO::Memory.new
      Crystalline::CLI.run(["completions", shell], comp_out, IO::Memory.new).should eq(0)
      comp_out.to_s.should contain("crystalline")
    end

    with_temp_dir do |dir|
      recipe_path = File.join(dir, "lamp.cryst.yml")
      glb_path = File.join(dir, "lamp.glb")
      Crystalline::CLI.run(["init", "streetscape", "-o", recipe_path], IO::Memory.new, IO::Memory.new).should eq(0)
      Crystalline::CLI.run(["generate", recipe_path, "-o", glb_path], IO::Memory.new, IO::Memory.new).should eq(0)
      File.size(glb_path).should be > 200
    end
  end
end
