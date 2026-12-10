module Crystalline
  module Generators
    # Synthesizes modular streetscape props: street lamps, bollards, slatted benches, transit kiosks, and composite kits.
    module Streetscape
      extend self

      def build(recipe : Recipe) : Geometry::MeshDocument
        doc = Geometry::MeshDocument.new(recipe.name)
        m_iron = doc.add_material(Geometry::PbrMaterial.new(
          "CastIron", MathUtil.srgb_to_linear(0.18, 0.20, 0.23), 0.78, 0.42
        ))
        m_wood = doc.add_material(Geometry::PbrMaterial.new(
          "WoodSlats", MathUtil.srgb_to_linear(0.46, 0.29, 0.16), 0.0, 0.74
        ))
        m_glow = doc.add_material(Geometry::PbrMaterial.new(
          "LanternGlow", MathUtil.srgb_to_linear(0.96, 0.88, 0.62), 0.0, 0.25,
          emissive: {0.95, 0.84, 0.52}
        ))
        m_glass = doc.add_material(Geometry::PbrMaterial.new(
          "ShelterGlass", MathUtil.srgb_to_linear(0.24, 0.34, 0.40), 0.10, 0.14
        ))

        p_iron = doc.primitive(m_iron)
        p_wood = doc.primitive(m_wood)
        p_glow = doc.primitive(m_glow)
        p_glass = doc.primitive(m_glass)

        part = recipe.string_param("part", "lamp").downcase
        scale = recipe.float_param("scale", 1.0).clamp(0.2, 5.0)
        rng = Rng.new(recipe.seed ^ 0x5354_5254_u64)

        case part
        when "lamp", "streetlight"
          h = recipe.float_param("height", 4.6).clamp(1.8, 12.0) * scale
          emit_lamp(p_iron, p_glow, 0.0, 0.0, h, scale)
        when "bollard"
          h = recipe.float_param("height", 0.95).clamp(0.4, 2.5) * scale
          emit_bollard(p_iron, p_glow, 0.0, 0.0, h, scale)
        when "bench"
          w = recipe.float_param("width", 1.8).clamp(0.8, 4.5) * scale
          emit_bench(p_iron, p_wood, 0.0, 0.0, w, scale)
        when "kiosk", "shelter"
          w = recipe.float_param("width", 3.0).clamp(1.5, 8.0) * scale
          h = recipe.float_param("height", 2.7).clamp(1.8, 5.0) * scale
          emit_kiosk(p_iron, p_wood, p_glow, p_glass, w, h, scale)
        when "kit", "ensemble"
          h = recipe.float_param("height", 4.4).clamp(1.8, 12.0) * scale
          w = recipe.float_param("width", 1.8).clamp(0.8, 4.5) * scale
          emit_bench(p_iron, p_wood, 0.0, 0.0, w, scale)
          emit_lamp(p_iron, p_glow, -w * 0.9 - 0.3 * scale, rng.range(-0.15, 0.15) * scale, h, scale)
          emit_bollard(p_iron, p_glow, w * 0.85 + 0.25 * scale, 0.35 * scale, 0.95 * scale, scale)
          emit_bollard(p_iron, p_glow, w * 0.85 + 0.25 * scale, -0.35 * scale, 0.95 * scale, scale)
        else
          raise GeneratorError.new("Unsupported streetscape part '#{part}' (expected lamp, bollard, bench, kiosk, or kit)")
        end

        doc
      end

      private def emit_lamp(
        p_iron : Geometry::PrimitiveBuilder,
        p_glow : Geometry::PrimitiveBuilder,
        cx : Float64,
        cz : Float64,
        height : Float64,
        scale : Float64,
      ) : Nil
        r_base = 0.24 * scale
        profile = [
          {r_base, 0.0},
          {r_base, 0.18 * scale},
          {r_base * 0.72, 0.24 * scale},
          {r_base * 0.65, 0.72 * scale},
          {r_base * 0.40, 0.82 * scale},
          {r_base * 0.28, height * 0.82},
          {r_base * 0.36, height * 0.84},
          {r_base * 0.26, height * 0.86},
        ]
        p_iron.add_lathe(profile, cx: cx, cz: cz, segs: 12)

        arm_reach = 0.78 * scale
        arm_y = height * 0.84
        ctrl = [
          Vec3.new(cx, arm_y, cz),
          Vec3.new(cx + arm_reach * 0.45, arm_y + 0.42 * scale, cz),
          Vec3.new(cx + arm_reach, arm_y + 0.26 * scale, cz),
        ]
        rad = 0.042 * scale
        p_iron.add_swept_tube(ctrl, [rad, rad * 0.9, rad * 0.8], segs: 8, substeps: 3, cap_top: true)

        lx = cx + arm_reach
        hood_y = arm_y + 0.24 * scale
        p_iron.add_lathe([
          {0.0, hood_y + 0.18 * scale},
          {0.18 * scale, hood_y + 0.04 * scale},
          {0.20 * scale, hood_y},
          {0.02 * scale, hood_y},
        ], cx: lx, cz: cz, segs: 10)
        p_glow.add_lathe([
          {0.04 * scale, hood_y - 0.22 * scale},
          {0.13 * scale, hood_y - 0.14 * scale},
          {0.14 * scale, hood_y},
        ], cx: lx, cz: cz, segs: 10, cap_top: false)
      end

      private def emit_bollard(
        p_iron : Geometry::PrimitiveBuilder,
        p_glow : Geometry::PrimitiveBuilder,
        cx : Float64,
        cz : Float64,
        height : Float64,
        scale : Float64,
      ) : Nil
        r = 0.11 * scale
        p_iron.add_lathe([
          {r * 1.45, 0.0},
          {r * 1.45, 0.08 * scale},
          {r * 1.05, 0.12 * scale},
          {r, height * 0.72},
        ], cx: cx, cz: cz, segs: 12)
        p_glow.add_lathe([
          {r * 0.98, height * 0.72},
          {r * 0.98, height * 0.80},
        ], cx: cx, cz: cz, segs: 12, cap_bottom: false, cap_top: false)
        p_iron.add_lathe([
          {r * 1.08, height * 0.80},
          {r, height * 0.92},
          {0.0, height},
        ], cx: cx, cz: cz, segs: 12, cap_bottom: true, cap_top: false)
      end

      private def emit_bench(
        p_iron : Geometry::PrimitiveBuilder,
        p_wood : Geometry::PrimitiveBuilder,
        cx : Float64,
        cz : Float64,
        width : Float64,
        scale : Float64,
      ) : Nil
        seat_y = 0.44 * scale
        seat_d = 0.56 * scale
        leg_x = width * 0.42

        [-leg_x, leg_x].each do |leg_pos_x|
          p_iron.add_box(cx + leg_pos_x, seat_y * 0.5, cz + seat_d * 0.32, 0.06 * scale, seat_y, 0.08 * scale)
          p_iron.add_box(cx + leg_pos_x, seat_y * 0.5, cz - seat_d * 0.32, 0.06 * scale, seat_y, 0.08 * scale)
          p_iron.add_box(cx + leg_pos_x, seat_y - 0.04 * scale, cz, 0.06 * scale, 0.07 * scale, seat_d)
          p_iron.add_box(cx + leg_pos_x, seat_y + 0.16 * scale, cz - seat_d * 0.40, 0.05 * scale, 0.46 * scale, 0.06 * scale)
          p_iron.add_box(cx + leg_pos_x, seat_y + 0.22 * scale, cz, 0.06 * scale, 0.05 * scale, seat_d * 0.85)
        end

        4.times do |i|
          z_off = (-0.36 + i * 0.24) * seat_d
          p_wood.add_box_uv(cx, seat_y + 0.03 * scale, cz + z_off, width, 0.04 * scale, 0.11 * scale, 0.8)
        end

        3.times do |i|
          by = seat_y + (0.18 + i * 0.13) * scale
          p_wood.add_box_uv(cx, by, cz - seat_d * 0.38, width, 0.09 * scale, 0.04 * scale, 0.8)
        end
      end

      private def emit_kiosk(
        p_iron : Geometry::PrimitiveBuilder,
        p_wood : Geometry::PrimitiveBuilder,
        p_glow : Geometry::PrimitiveBuilder,
        p_glass : Geometry::PrimitiveBuilder,
        width : Float64,
        height : Float64,
        scale : Float64,
      ) : Nil
        depth = 1.45 * scale
        hw = width * 0.46
        hd = depth * 0.42

        # Grounded plinth
        p_iron.add_box_uv(0.0, 0.06 * scale, 0.0, width + 0.2 * scale, 0.12 * scale, depth + 0.2 * scale, 0.5)

        # Structural corner columns
        [-hw, hw].each do |px|
          [-hd, hd].each do |pz|
            p_iron.add_box(px, height * 0.5, pz, 0.10 * scale, height, 0.10 * scale)
          end
        end

        # Back and side glazing panels
        p_glass.add_box_uv(0.0, height * 0.52, -hd, width - 0.22 * scale, height * 0.78, 0.03 * scale, 0.5)
        p_glass.add_box_uv(-hw, height * 0.52, 0.0, 0.03 * scale, height * 0.78, depth - 0.28 * scale, 0.5)
        p_glass.add_box_uv(hw, height * 0.52, 0.0, 0.03 * scale, height * 0.78, depth - 0.28 * scale, 0.5)

        # Interior slatted bench
        p_wood.add_box_uv(0.0, 0.48 * scale, -hd + 0.28 * scale, width * 0.72, 0.06 * scale, 0.42 * scale, 0.6)

        # Cantilevered canopy + light strip
        p_iron.add_box_uv(0.0, height + 0.08 * scale, 0.12 * scale, width + 0.5 * scale, 0.16 * scale, depth + 0.6 * scale, 0.4)
        p_glow.add_box(0.0, height - 0.01 * scale, 0.05 * scale, width * 0.80, 0.04 * scale, 0.16 * scale)
      end
    end
  end
end
