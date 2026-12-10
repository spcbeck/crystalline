module Crystalline
  module Generators
    # Synthesizes orthogonal 3D space-frame trusses and half-built scaffolding cages with optional gussets, catwalks, and broken cantilevers.
    module Truss
      extend self

      def build(recipe : Recipe) : Geometry::MeshDocument
        doc = Geometry::MeshDocument.new(recipe.name)
        m_steel = doc.add_material(Geometry::PbrMaterial.new(
          "TrussSteel", MathUtil.srgb_to_linear(0.54, 0.57, 0.61), 0.72, 0.42
        ))
        m_brace = doc.add_material(Geometry::PbrMaterial.new(
          "TrussBraceDark", MathUtil.srgb_to_linear(0.32, 0.34, 0.38), 0.65, 0.52
        ))
        m_deck = doc.add_material(Geometry::PbrMaterial.new(
          "TrussCatwalkDeck", MathUtil.srgb_to_linear(0.42, 0.43, 0.45), 0.58, 0.64
        ))
        p_steel = doc.primitive(m_steel)
        p_brace = doc.primitive(m_brace)
        p_deck = doc.primitive(m_deck)

        bx = recipe.int_param("bays_x", 3).clamp(1, 24)
        by = recipe.int_param("bays_y", 4).clamp(1, 24)
        bz = recipe.int_param("bays_z", 2).clamp(1, 24)
        bay = recipe.float_param("bay_size", 4.0).clamp(0.5, 50.0)
        rad = recipe.float_param("beam_radius", 0.14).clamp(0.02, 2.0)
        damage = recipe.float_param("damage_ratio", 0.25).clamp(0.0, 0.9)
        brace_style = recipe.string_param("brace_style", "cross").downcase
        unless {"cross", "single", "none"}.includes?(brace_style)
          raise GeneratorError.new("Unsupported truss brace_style '#{brace_style}' (expected cross, single, or none)")
        end
        with_gussets = recipe.bool_param("with_gussets", true)
        with_catwalks = recipe.bool_param("with_catwalks", false)
        rng = Rng.new(recipe.seed ^ 0x5452_5553_u64)

        active = build_occupancy(bx, by, bz, bay, damage, rng)
        emit_frame_struts(p_steel, active, bx, by, bz, bay, rad, with_gussets)
        if brace_style != "none"
          emit_diagonal_braces(p_brace, active, bx, by, bz, bay, rad * 0.68, brace_style, rng)
        end
        if with_catwalks
          emit_catwalks(p_deck, p_brace, active, bx, by, bz, bay, rad, rng)
        end
        doc
      end

      private def build_occupancy(
        bx : Int32, by : Int32, bz : Int32,
        bay : Float64, damage : Float64, rng : Rng,
      ) : Set({Int32, Int32, Int32})
        _ = bay
        active = Set({Int32, Int32, Int32}).new
        bx.times do |x|
          by.times do |y|
            bz.times do |z|
              height_frac = by > 1 ? y.to_f64 / (by - 1) : 0.0
              drop_prob = damage * (0.35 + 0.95 * height_frac)
              next if y > 0 && rng.chance?(drop_prob)
              active << {x, y, z}
            end
          end
        end
        active << {0, 0, 0} if active.empty?
        active
      end

      private def emit_frame_struts(
        prim : Geometry::PrimitiveBuilder,
        active : Set({Int32, Int32, Int32}),
        bx : Int32, by : Int32, bz : Int32,
        bay : Float64, rad : Float64,
        with_gussets : Bool,
      ) : Nil
        ox = -(bx * bay) * 0.5
        oz = -(bz * bay) * 0.5
        # Vertical posts along grid corners bordering any active bay
        (bx + 1).times do |gx|
          (bz + 1).times do |grid_z|
            (0...by).each do |y|
              next unless has_corner_bay?(active, gx, y, grid_z)
              px = ox + gx * bay
              pz = oz + grid_z * bay
              prim.add_box(px, (y + 0.5) * bay, pz, rad * 2.0, bay + rad * 2.0, rad * 2.0)
              if with_gussets
                prim.add_box(px, y * bay, pz, rad * 2.75, rad * 2.75, rad * 2.75)
              end
            end
          end
        end

        # Horizontal X and Z chord beams bordering active bays
        (0..by).each do |gy|
          (bz + 1).times do |grid_z|
            bx.times do |x|
              next unless active.includes?({x, gy, grid_z}) || active.includes?({x, gy - 1, grid_z}) ||
                          active.includes?({x, gy, grid_z - 1}) || active.includes?({x, gy - 1, grid_z - 1})
              cx = ox + (x + 0.5) * bay
              pz = oz + grid_z * bay
              prim.add_box(cx, gy * bay, pz, bay + rad * 1.4, rad * 1.8, rad * 1.8)
            end
          end
          (bx + 1).times do |gx|
            bz.times do |z|
              next unless active.includes?({gx, gy, z}) || active.includes?({gx - 1, gy, z}) ||
                          active.includes?({gx, gy - 1, z}) || active.includes?({gx - 1, gy - 1, z})
              px = ox + gx * bay
              cz = oz + (z + 0.5) * bay
              prim.add_box(px, gy * bay, cz, rad * 1.8, rad * 1.8, bay + rad * 1.4)
            end
          end
        end
      end

      private def emit_diagonal_braces(
        prim : Geometry::PrimitiveBuilder,
        active : Set({Int32, Int32, Int32}),
        bx : Int32, by : Int32, bz : Int32,
        bay : Float64, rad : Float64,
        brace_style : String,
        rng : Rng,
      ) : Nil
        _ = by
        ox = -(bx * bay) * 0.5
        oz = -(bz * bay) * 0.5
        active.each do |x, y, z|
          x0 = ox + x * bay
          x1 = x0 + bay
          y0 = y * bay
          y1 = y0 + bay
          z0 = oz + z * bay
          z1 = z0 + bay
          next unless rng.chance?(0.72)

          if brace_style == "single"
            if ((x + y + z) % 2) == 0
              prim.add_swept_tube([Vec3.new(x0, y0, z0), Vec3.new(x1, y1, z0)], [rad, rad], 4, substeps: 1)
            else
              prim.add_swept_tube([Vec3.new(x1, y0, z1), Vec3.new(x0, y1, z1)], [rad, rad], 4, substeps: 1)
            end
          else
            prim.add_swept_tube([Vec3.new(x0, y0, z0), Vec3.new(x1, y1, z0)], [rad, rad], 4, substeps: 1)
            prim.add_swept_tube([Vec3.new(x1, y0, z1), Vec3.new(x0, y1, z1)], [rad, rad], 4, substeps: 1)
          end
        end
      end

      private def emit_catwalks(
        p_deck : Geometry::PrimitiveBuilder,
        p_rail : Geometry::PrimitiveBuilder,
        active : Set({Int32, Int32, Int32}),
        bx : Int32, by : Int32, bz : Int32,
        bay : Float64, rad : Float64,
        rng : Rng,
      ) : Nil
        _ = by
        ox = -(bx * bay) * 0.5
        oz = -(bz * bay) * 0.5
        deck_t = Math.max(0.08, rad * 0.7)
        rail_h = Math.min(1.05, bay * 0.42)
        rail_t = Math.max(0.05, rad * 0.45)

        active.each do |x, y, z|
          next if y == 0 || !rng.chance?(0.55)
          cx = ox + (x + 0.5) * bay
          cz = oz + (z + 0.5) * bay
          floor_y = y * bay + rad * 0.9
          span = bay - rad * 1.4
          p_deck.add_box_uv(cx, floor_y, cz, span, deck_t, span, 0.5)

          unless active.includes?({x, y, z + 1})
            p_rail.add_box(cx, floor_y + rail_h, oz + (z + 1) * bay, span, rail_t, rail_t)
          end
          unless active.includes?({x, y, z - 1})
            p_rail.add_box(cx, floor_y + rail_h, oz + z * bay, span, rail_t, rail_t)
          end
        end
      end

      private def has_corner_bay?(active : Set({Int32, Int32, Int32}), gx : Int32, y : Int32, gz : Int32) : Bool
        active.includes?({gx, y, gz}) || active.includes?({gx - 1, y, gz}) ||
          active.includes?({gx, y, gz - 1}) || active.includes?({gx - 1, y, gz - 1})
      end
    end
  end
end
