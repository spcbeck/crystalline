require "yaml"

module Crystalline
  # Declarative procedural 3D recipe loaded from `*.cryst.yml` YAML files.
  struct Recipe
    VALID_PHYSICS_SHAPES = {"auto", "box", "sphere", "capsule"}

    getter kind : String
    getter name : String
    getter seed : UInt64
    getter variations : Int32
    getter output : String?
    getter? emit_uv2 : Bool
    getter uv2_margin : Float64
    getter? emit_physics : Bool
    getter physics_shape : String
    getter physics_mass : Float64?
    getter params : Hash(String, YAML::Any)

    def initialize(
      @kind : String,
      @name : String = "ProceduralMesh",
      @seed : UInt64 = 1_u64,
      @params : Hash(String, YAML::Any) = {} of String => YAML::Any,
      @variations : Int32 = 1,
      @output : String? = nil,
      @emit_uv2 : Bool = true,
      @uv2_margin : Float64 = 0.004,
      @emit_physics : Bool = false,
      @physics_shape : String = "auto",
      @physics_mass : Float64? = nil,
    )
      @physics_shape = @physics_shape.downcase
      raise RecipeError.new("Recipe 'variations' must be >= 1 (got #{@variations})") if @variations < 1
      if @uv2_margin < 0.0 || @uv2_margin >= 0.25
        raise RecipeError.new("Recipe 'uv2_margin' must be in [0.0, 0.25) (got #{@uv2_margin})")
      end
      unless VALID_PHYSICS_SHAPES.includes?(@physics_shape)
        raise RecipeError.new("Recipe 'physics_shape' must be auto, box, sphere, or capsule (got '#{@physics_shape}')")
      end
      if mass = @physics_mass
        if mass <= 0.0 || !mass.finite?
          raise RecipeError.new("Recipe 'physics_mass' must be > 0.0 (got #{mass})")
        end
      end
    end

    def self.load(path : String, seed_override : UInt64? = nil) : Recipe
      raise RecipeError.new("Recipe file not found: #{path}") unless File.file?(path)
      from_yaml(File.read(path), seed_override)
    rescue ex : YAML::ParseException
      raise RecipeError.new("Failed to parse recipe YAML '#{path}': #{ex.message}")
    end

    def self.from_yaml(content : String, seed_override : UInt64? = nil) : Recipe
      raw = YAML.parse(content)
      root = raw.as_h? || raise RecipeError.new("Recipe must be a YAML mapping")
      kind = root["kind"]?.try(&.as_s?) || raise RecipeError.new("Recipe is missing required string key 'kind'")
      name = root["name"]?.try(&.as_s?) || "Crystalline#{kind.capitalize}"
      parsed_seed = if s = root["seed"]?
                      s.as_i64?.try(&.to_u64!) || s.as_s?.try(&.to_u64?) || raise RecipeError.new("Invalid recipe 'seed'")
                    else
                      1_u64
                    end
      seed = seed_override || parsed_seed

      variations = if v = root["variations"]?
                     v_int = v.as_i64?.try(&.to_i32)
                     raise RecipeError.new("Recipe 'variations' must be an integer >= 1") unless v_int && v_int >= 1
                     v_int
                   else
                     1
                   end
      output = root["output"]?.try(&.as_s?)
      emit_uv2 = if uv2_raw = root["emit_uv2"]?
                   b = uv2_raw.as_bool?
                   raise RecipeError.new("Recipe 'emit_uv2' must be a boolean") if b.nil? && !uv2_raw.raw.nil?
                   b.nil? ? true : b
                 else
                   true
                 end
      uv2_margin = if m_raw = root["uv2_margin"]?
                     mv = m_raw.as_f?.try(&.to_f64) || m_raw.as_i64?.try(&.to_f64)
                     raise RecipeError.new("Recipe 'uv2_margin' must be a number in [0.0, 0.25)") if mv.nil? && !m_raw.raw.nil?
                     mv || 0.004
                   else
                     0.004
                   end

      emit_physics = if phys_raw = root["emit_physics"]?
                       phys_bool = phys_raw.as_bool?
                       raise RecipeError.new("Recipe 'emit_physics' must be a boolean") if phys_bool.nil? && !phys_raw.raw.nil?
                       phys_bool.nil? ? false : phys_bool
                     else
                       false
                     end
      physics_shape = if shape_raw = root["physics_shape"]?
                        shape_str = shape_raw.as_s?
                        raise RecipeError.new("Recipe 'physics_shape' must be a string") if shape_str.nil? && !shape_raw.raw.nil?
                        shape_str || "auto"
                      else
                        "auto"
                      end
      physics_mass = if mass_raw = root["physics_mass"]?
                       if mass_raw.raw.nil?
                         nil
                       else
                         mv = mass_raw.as_f?.try(&.to_f64) || mass_raw.as_i64?.try(&.to_f64)
                         raise RecipeError.new("Recipe 'physics_mass' must be a positive number") unless mv
                         mv
                       end
                     end

      params = {} of String => YAML::Any
      if raw_params = root["params"]?.try(&.as_h?)
        raw_params.each do |key, val|
          params[key.as_s] = val
        end
      end
      Recipe.new(
        kind.downcase,
        name,
        seed,
        params,
        variations,
        output,
        emit_uv2,
        uv2_margin,
        emit_physics,
        physics_shape,
        physics_mass
      )
    rescue ex : YAML::ParseException
      raise RecipeError.new("Failed to parse recipe YAML: #{ex.message}")
    end

    def float_param(key : String, default : Float64) : Float64
      return default unless val = @params[key]?
      val.as_f?.try(&.to_f64) || val.as_i64?.try(&.to_f64) || default
    end

    def int_param(key : String, default : Int32) : Int32
      return default unless val = @params[key]?
      val.as_i64?.try(&.to_i32) || default
    end

    def bool_param(key : String, default : Bool) : Bool
      return default unless val = @params[key]?
      b = val.as_bool?
      b.nil? ? default : b
    end

    def string_param(key : String, default : String) : String
      return default unless val = @params[key]?
      val.as_s? || default
    end

    # Parses an optional `[[x, z], ...]` polygon footprint array from recipe params.
    def polygon_param(key : String) : Array(Vec2)?
      return unless val = @params[key]?
      return if val.raw.nil?
      arr = val.as_a? || raise RecipeError.new("Recipe param '#{key}' must be an array of [x, z] coordinate pairs")
      pts = arr.map do |entry|
        pair = entry.as_a?
        if pair && pair.size == 2
          x = pair[0].as_f?.try(&.to_f64) || pair[0].as_i64?.try(&.to_f64)
          z = pair[1].as_f?.try(&.to_f64) || pair[1].as_i64?.try(&.to_f64)
          if x && z
            Vec2.new(x, z)
          else
            raise RecipeError.new("Recipe param '#{key}' vertices must be numeric [x, z] pairs")
          end
        elsif h = entry.as_h?
          x = h["x"]?.try { |v| v.as_f?.try(&.to_f64) || v.as_i64?.try(&.to_f64) }
          z = (h["z"]? || h["y"]?).try { |v| v.as_f?.try(&.to_f64) || v.as_i64?.try(&.to_f64) }
          if x && z
            Vec2.new(x, z)
          else
            raise RecipeError.new("Recipe param '#{key}' vertices must contain numeric x and z keys")
          end
        else
          raise RecipeError.new("Recipe param '#{key}' vertices must be [x, z] pairs")
        end
      end
      raise RecipeError.new("Recipe param '#{key}' must contain at least 3 vertices") if pts.size < 3
      pts
    end

    def with_seed(new_seed : UInt64) : Recipe
      Recipe.new(
        @kind,
        @name,
        new_seed,
        @params,
        @variations,
        @output,
        @emit_uv2,
        @uv2_margin,
        @emit_physics,
        @physics_shape,
        @physics_mass
      )
    end

    # Returns a cloned recipe with optional seed, parameter overrides, and variation count applied.
    def with_overrides(
      seed_override : UInt64? = nil,
      param_overrides : Hash(String, YAML::Any)? = nil,
      variations_override : Int32? = nil,
      emit_uv2_override : Bool? = nil,
      uv2_margin_override : Float64? = nil,
      emit_physics_override : Bool? = nil,
      physics_shape_override : String? = nil,
      physics_mass_override : Float64? = nil,
    ) : Recipe
      merged = @params.dup
      if overrides = param_overrides
        overrides.each { |k, v| merged[k] = v }
      end
      Recipe.new(
        @kind,
        @name,
        seed_override || @seed,
        merged,
        variations_override || @variations,
        @output,
        emit_uv2_override.nil? ? @emit_uv2 : emit_uv2_override,
        uv2_margin_override || @uv2_margin,
        emit_physics_override.nil? ? @emit_physics : emit_physics_override,
        physics_shape_override || @physics_shape,
        physics_mass_override || @physics_mass
      )
    end
  end
end
