require "json"
require "../crystalline"

module Crystalline
  # Command-line runner for `crystalline`.
  module CLI
    extend self

    def run(args : Array(String), stdout : IO = STDOUT, stderr : IO = STDERR) : Int32
      return print_help(stdout) if args.empty? || args.includes?("-h") || args.includes?("--help")
      if args.includes?("-v") || args.includes?("--version")
        stdout.puts "crystalline #{Crystalline::VERSION}"
        return 0
      end

      cmd = args[0]
      rest = args[1..]
      case cmd
      when "init"
        run_init(rest, stdout, stderr)
      when "generate", "gen"
        run_generate(rest, stdout, stderr)
      when "list", "ls"
        run_list(rest, stdout, stderr)
      when "completions"
        run_completions(rest, stdout, stderr)
      else
        stderr.puts "Error: unknown command '#{cmd}' (expected: init, generate, list, completions)"
        1
      end
    rescue ex
      stderr.puts "Error: #{ex.message}"
      1
    end

    private def run_init(args : Array(String), stdout : IO, stderr : IO) : Int32
      kind = "truss"
      out_path : String? = nil
      i = 0
      while i < args.size
        arg = args[i]
        if (arg == "-o" || arg == "--out") && i + 1 < args.size
          out_path = args[i + 1]
          i += 2
        elsif !arg.starts_with?("-")
          kind = arg
          i += 1
        else
          stderr.puts "Error: invalid option '#{arg}' for init"
          return 1
        end
      end

      yaml = Crystalline.starter_recipe_yaml(kind)
      target = out_path || "#{kind}.cryst.yml"
      FileUtils.mkdir_p(File.dirname(target))
      File.write(target, yaml)
      stdout.puts "Created #{target} (kind=#{kind})"
      0
    end

    private def run_generate(args : Array(String), stdout : IO, stderr : IO) : Int32
      recipe_path : String? = nil
      out_path : String? = nil
      seed_override : UInt64? = nil
      variations_override : Int32? = nil
      seed_step : UInt64 = 1_u64
      emit_uv2_override : Bool? = nil
      uv2_margin_override : Float64? = nil
      json_mode = false

      i = 0
      while i < args.size
        arg = args[i]
        if (arg == "-o" || arg == "--out") && i + 1 < args.size
          out_path = args[i + 1]
          i += 2
        elsif arg == "--seed" && i + 1 < args.size
          seed_override = args[i + 1].to_u64? || raise RecipeError.new("Invalid --seed value '#{args[i + 1]}'")
          i += 2
        elsif arg == "--variations" && i + 1 < args.size
          v = args[i + 1].to_i32?
          raise RecipeError.new("Invalid --variations value '#{args[i + 1]}' (expected integer >= 1)") unless v && v >= 1
          variations_override = v
          i += 2
        elsif arg == "--seed-step" && i + 1 < args.size
          s = args[i + 1].to_u64?
          raise RecipeError.new("Invalid --seed-step value '#{args[i + 1]}' (expected integer >= 1)") unless s && s >= 1_u64
          seed_step = s
          i += 2
        elsif arg == "--no-uv2"
          emit_uv2_override = false
          i += 1
        elsif arg == "--uv2-margin" && i + 1 < args.size
          margin = args[i + 1].to_f64?
          raise RecipeError.new("Invalid --uv2-margin value '#{args[i + 1]}' (expected float in [0.0, 0.25))") unless margin && margin >= 0.0 && margin < 0.25
          uv2_margin_override = margin
          i += 2
        elsif arg == "--json"
          json_mode = true
          i += 1
        elsif !arg.starts_with?("-") && recipe_path.nil?
          recipe_path = arg
          i += 1
        else
          stderr.puts "Error: invalid argument '#{arg}' for generate"
          return 1
        end
      end

      unless in_path = recipe_path
        stderr.puts "Error: generate requires <recipe.cryst.yml>"
        return 1
      end

      recipe = Recipe.load(in_path, seed_override).with_overrides(
        emit_uv2_override: emit_uv2_override,
        uv2_margin_override: uv2_margin_override
      )
      stem = Crystalline.stem_from_path(in_path)
      n_vars = variations_override || recipe.variations
      width = n_vars >= 100 ? 3 : 2

      results = [] of NamedTuple(
        output: String,
        name: String,
        kind: String,
        seed: UInt64,
        triangles: Int32,
        vertices: Int32,
        materials: Int32,
        bytes: Int64)

      n_vars.times do |idx|
        var_seed = recipe.seed &+ (idx.to_u64 * seed_step)
        var_recipe = recipe.with_seed(var_seed)
        target = resolve_output_target(out_path, stem, n_vars, idx, width)
        doc = Crystalline.generate(var_recipe)
        GlbWriter.write(doc, target)
        results << {
          output:    target,
          name:      doc.name,
          kind:      var_recipe.kind,
          seed:      var_seed,
          triangles: doc.total_triangles,
          vertices:  doc.total_vertices,
          materials: doc.active_material_count,
          bytes:     File.size(target).to_i64,
        }
      end

      if json_mode
        if results.size == 1
          stdout.puts results[0].to_json
        else
          stdout.puts({"recipe" => in_path, "variations" => results.size, "outputs" => results}.to_json)
        end
      else
        results.each do |res|
          stdout.puts "Generated #{res[:output]} (#{res[:name]}: #{res[:triangles]} tris, seed=#{res[:seed]})"
        end
      end
      0
    end

    private def run_list(args : Array(String), stdout : IO, stderr : IO) : Int32
      json_mode = false
      args.each do |arg|
        if arg == "--json"
          json_mode = true
        else
          stderr.puts "Error: invalid option '#{arg}' for list"
          return 1
        end
      end

      catalog = Crystalline.generator_catalog
      if json_mode
        stdout.puts({"generators" => catalog}.to_json)
      else
        stdout.puts "Available crystalline generators:"
        catalog.each do |entry|
          aliases = entry.aliases.empty? ? "" : " (aliases: #{entry.aliases.join(", ")})"
          stdout.puts "  #{entry.kind}#{aliases}"
          stdout.puts "    #{entry.summary}"
          stdout.puts "    params: #{entry.key_params.join(", ")}"
        end
      end
      0
    end

    private def run_completions(args : Array(String), stdout : IO, stderr : IO) : Int32
      shell = args.first?.try(&.downcase)
      case shell
      when "bash"
        stdout.puts <<-BASH
          _crystalline_completions() {
            local cur prev
            cur="${COMP_WORDS[COMP_CWORD]}"
            prev="${COMP_WORDS[COMP_CWORD-1]}"
            if [[ ${COMP_CWORD} -eq 1 ]]; then
              COMPREPLY=( $(compgen -W "init generate gen list completions --version --help" -- "${cur}") )
              return 0
            fi
            case "${COMP_WORDS[1]}" in
              init)
                COMPREPLY=( $(compgen -W "truss tree building streetscape -o --out" -- "${cur}") )
                ;;
              generate|gen)
                COMPREPLY=( $(compgen -W "-o --out --seed --variations --seed-step --no-uv2 --uv2-margin --json" -- "${cur}") )
                ;;
              list|ls)
                COMPREPLY=( $(compgen -W "--json" -- "${cur}") )
                ;;
              completions)
                COMPREPLY=( $(compgen -W "bash zsh fish" -- "${cur}") )
                ;;
            esac
          }
          complete -F _crystalline_completions crystalline
          BASH
        0
      when "zsh"
        stdout.puts <<-ZSH
          #compdef crystalline
          _crystalline() {
            local -a cmds kinds
            cmds=(
              'init:Scaffold a starter recipe YAML'
              'generate:Synthesize deterministic GLB geometry'
              'gen:Alias for generate'
              'list:List built-in generators and parameters'
              'completions:Print shell completion script'
            )
            kinds=('truss' 'tree' 'building' 'streetscape')
            if (( CURRENT == 2 )); then
              _describe 'command' cmds
            elif [[ "${words[2]}" == "init" ]]; then
              _arguments '-o[Output path]:file:_files' '1:kind:(truss tree building streetscape)'
            elif [[ "${words[2]}" == "generate" || "${words[2]}" == "gen" ]]; then
              _arguments '-o[Output path]:file:_files' '--seed[Seed override]:seed:' '--variations[Variation count]:count:' '--seed-step[Seed step]:step:' '--no-uv2[Omit TEXCOORD_1 bake atlas]' '--uv2-margin[UV2 chart margin]:margin:' '--json[Print JSON summary]' '1:recipe:_files'
            elif [[ "${words[2]}" == "completions" ]]; then
              _arguments '1:shell:(bash zsh fish)'
            fi
          }
          _crystalline "$@"
          ZSH
        0
      when "fish"
        stdout.puts <<-FISH
          complete -c crystalline -f
          complete -c crystalline -n "__fish_use_subcommand" -a "init generate gen list completions"
          complete -c crystalline -n "__fish_seen_subcommand_from init" -a "truss tree building streetscape"
          complete -c crystalline -n "__fish_seen_subcommand_from generate gen" -l seed -l variations -l seed-step -l no-uv2 -l uv2-margin -l json -s o -l out
          complete -c crystalline -n "__fish_seen_subcommand_from list ls" -l json
          complete -c crystalline -n "__fish_seen_subcommand_from completions" -a "bash zsh fish"
          FISH
        0
      else
        stderr.puts "Error: completions requires <bash|zsh|fish>"
        1
      end
    end

    private def resolve_output_target(
      out_path : String?,
      stem : String,
      n_vars : Int32,
      idx : Int32,
      width : Int32,
    ) : String
      if n_vars == 1
        return out_path || "#{stem}.glb"
      end

      suffix = "_v#{(idx + 1).to_s.rjust(width, '0')}.glb"
      if target = out_path
        if target.downcase.ends_with?(".glb")
          base = target[0...(target.size - 4)]
          "#{base}#{suffix}"
        else
          File.join(target, "#{stem}#{suffix}")
        end
      else
        "#{stem}#{suffix}"
      end
    end

    private def print_help(io : IO) : Int32
      io.puts <<-HELP
        crystalline #{Crystalline::VERSION} — Pure-Crystal procedural 3D geometry generator

        Usage:
          crystalline <command> [options]

        Commands:
          init [truss|tree|building|streetscape] -o <recipe.cryst.yml>   Scaffold a starter recipe YAML
          generate <recipe.cryst.yml> -o <out.glb|dir> [options]         Synthesize deterministic GLB geometry
          list [--json]                                                  List built-in generators and parameters
          completions <bash|zsh|fish>                                    Print shell completions script

        Generate Options:
          -o, --out <path>       Output .glb path (or directory / base stem for multi-variation runs)
          --seed <N>             Override the recipe seed
          --variations <N>       Emit N deterministic variations (_v01.._vN) incrementing seed by --seed-step
          --seed-step <N>        Seed increment between variations (default: 1)
          --no-uv2               Omit auto-packed non-overlapping TEXCOORD_1 bake UVs
          --uv2-margin <F>       Chart padding ratio in [0.0, 0.25) for TEXCOORD_1 packing (default: 0.004)
          --json                 Print machine-readable JSON generation summary

        Global Options:
          -v, --version   Print version and exit
          -h, --help      Show this help
        HELP
      0
    end
  end
end
