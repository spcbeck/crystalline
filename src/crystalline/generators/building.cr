module Crystalline
  module Generators
    # Synthesizes parametric buildings with foundation plinths, corner trim boards, framed windows, entrances, rooftop details, and pitched, hip, or parapet roofs.
    module Building
      extend self

      def build(recipe : Recipe) : Geometry::MeshDocument
        doc = Geometry::MeshDocument.new(recipe.name)
        m_found = doc.add_material(Geometry::PbrMaterial.new(
          "FoundationBase", MathUtil.srgb_to_linear(0.38, 0.37, 0.35), 0.0, 0.92
        ))
        m_wall = doc.add_material(Geometry::PbrMaterial.new(
          "ClapboardWall", MathUtil.srgb_to_linear(0.68, 0.72, 0.66), 0.0, 0.78
        ))
        m_trim = doc.add_material(Geometry::PbrMaterial.new(
          "WhiteTrim", MathUtil.srgb_to_linear(0.94, 0.93, 0.90), 0.0, 0.65
        ))
        m_roof = doc.add_material(Geometry::PbrMaterial.new(
          "ShingleRoof", MathUtil.srgb_to_linear(0.28, 0.29, 0.31), 0.0, 0.88
        ))
        m_glass = doc.add_material(Geometry::PbrMaterial.new(
          "WindowGlass", MathUtil.srgb_to_linear(0.18, 0.28, 0.38), 0.15, 0.12
        ))
        m_door = doc.add_material(Geometry::PbrMaterial.new(
          "DoorWood", MathUtil.srgb_to_linear(0.36, 0.20, 0.12), 0.0, 0.70
        ))
        m_metal = doc.add_material(Geometry::PbrMaterial.new(
          "RoofMetal", MathUtil.srgb_to_linear(0.48, 0.50, 0.54), 0.65, 0.45
        ))

        p_found = doc.primitive(m_found)
        p_wall = doc.primitive(m_wall)
        p_trim = doc.primitive(m_trim)
        p_roof = doc.primitive(m_roof)
        p_glass = doc.primitive(m_glass)
        p_door = doc.primitive(m_door)
        p_metal = doc.primitive(m_metal)

        width = recipe.float_param("width", 7.4).clamp(3.0, 80.0)
        depth = recipe.float_param("depth", 14.0).clamp(3.0, 80.0)
        stories = recipe.int_param("stories", 3).clamp(1, 16)
        story_h = recipe.float_param("story_height", 3.1).clamp(2.2, 6.0)
        roof_style = recipe.string_param("roof_style", "gable").downcase
        overhang = recipe.float_param("eaves_overhang", 0.40).clamp(0.0, 1.5)
        footprint_shape = recipe.string_param("footprint_shape", "rect").downcase
        custom_footprint = recipe.polygon_param("footprint")
        is_rect = custom_footprint.nil? && footprint_shape == "rect"

        with_porch = recipe.bool_param("with_porch", is_rect)
        with_stairs = recipe.bool_param("with_stairs", with_porch)
        with_windows = recipe.bool_param("with_windows", is_rect)
        with_door = recipe.bool_param("with_door", is_rect)
        with_rooftop = recipe.bool_param("with_rooftop_details", true)
        win_w = recipe.float_param("window_width", 1.05).clamp(0.4, 3.0)
        win_h = recipe.float_param("window_height", 1.45).clamp(0.5, story_h * 0.75)
        win_spacing = recipe.float_param("window_spacing", 2.6).clamp(1.2, 10.0)
        cornice_h = recipe.float_param("cornice_height", 0.18).clamp(0.05, 1.0)
        rng = Rng.new(recipe.seed ^ 0x424C_4447_u64)

        found_h = 0.70
        wall_h = stories * story_h
        eaves_y = found_h + wall_h

        unless is_rect
          poly = custom_footprint || shape_footprint(footprint_shape, width, depth)
          emit_polygon_building(
            p_found, p_wall, p_trim, p_roof, p_metal,
            poly, found_h, wall_h, cornice_h, overhang, with_rooftop, rng
          )
          if with_porch && width >= 3.8 && depth >= 4.0
            emit_front_porch(p_found, p_trim, p_roof, width, depth, found_h, with_stairs)
          end
          return doc
        end

        p_found.add_box_uv(0.0, found_h * 0.5, 0.0, width, found_h, depth, 0.35)
        p_wall.add_box_uv(0.0, found_h + wall_h * 0.5, 0.0, width, wall_h, depth, 0.25)

        # Corner trim boards + horizontal belt course
        [-width * 0.5, width * 0.5].each do |corner_x|
          [-depth * 0.5, depth * 0.5].each do |corner_z|
            p_trim.add_box(corner_x, found_h + wall_h * 0.5, corner_z, 0.16, wall_h, 0.16)
          end
        end
        p_trim.add_box(0.0, eaves_y - cornice_h * 0.5, 0.0, width + 0.16, cornice_h, depth + 0.16)

        if with_door
          emit_front_door(p_trim, p_door, depth, found_h, story_h)
        end

        if with_windows
          emit_windows(p_trim, p_glass, width, depth, found_h, stories, story_h, win_w, win_h, win_spacing, with_door)
        end

        case roof_style
        when "flat"
          p_roof.add_box_uv(0.0, eaves_y + 0.08, 0.0, width, 0.16, depth, 0.3)
          p_trim.add_box(0.0, eaves_y + 0.20, depth * 0.5, width + 0.24, 0.24, 0.18)
          p_trim.add_box(0.0, eaves_y + 0.20, -depth * 0.5, width + 0.24, 0.24, 0.18)
          p_trim.add_box(width * 0.5, eaves_y + 0.20, 0.0, 0.18, 0.24, depth + 0.24)
          p_trim.add_box(-width * 0.5, eaves_y + 0.20, 0.0, 0.18, 0.24, depth + 0.24)
          if with_rooftop
            emit_flat_rooftop_units(p_metal, p_trim, width, depth, eaves_y + 0.16, rng)
          end
        when "hip"
          emit_hip_roof(p_roof, p_trim, p_found, width, depth, eaves_y, overhang, with_rooftop, rng)
        when "gable"
          emit_gable_roof(p_wall, p_roof, p_trim, p_found, width, depth, eaves_y, overhang, with_rooftop, rng)
        else
          raise GeneratorError.new("Unsupported building roof_style '#{roof_style}' (expected gable, flat, or hip)")
        end

        if with_porch && width >= 3.8 && depth >= 4.0
          emit_front_porch(p_found, p_trim, p_roof, width, depth, found_h, with_stairs)
        end
        doc
      end

      private def shape_footprint(shape : String, width : Float64, depth : Float64) : Array(Vec2)
        hw = width * 0.5
        hd = depth * 0.5
        case shape
        when "l_shape"
          wing_w = width * 0.52
          wing_d = depth * 0.48
          [
            Vec2.new(-hw, -hd),
            Vec2.new(hw, -hd),
            Vec2.new(hw, -hd + wing_d),
            Vec2.new(-hw + wing_w, -hd + wing_d),
            Vec2.new(-hw + wing_w, hd),
            Vec2.new(-hw, hd),
          ]
        when "u_shape"
          leg_w = width * 0.30
          court_d = depth * 0.46
          [
            Vec2.new(-hw, -hd),
            Vec2.new(hw, -hd),
            Vec2.new(hw, hd),
            Vec2.new(hw - leg_w, hd),
            Vec2.new(hw - leg_w, hd - court_d),
            Vec2.new(-hw + leg_w, hd - court_d),
            Vec2.new(-hw + leg_w, hd),
            Vec2.new(-hw, hd),
          ]
        else
          raise GeneratorError.new("Unsupported building footprint_shape '#{shape}' (expected rect, l_shape, or u_shape)")
        end
      end

      private def emit_polygon_building(
        p_found : Geometry::PrimitiveBuilder,
        p_wall : Geometry::PrimitiveBuilder,
        p_trim : Geometry::PrimitiveBuilder,
        p_roof : Geometry::PrimitiveBuilder,
        p_metal : Geometry::PrimitiveBuilder,
        poly : Array(Vec2),
        found_h : Float64,
        wall_h : Float64,
        cornice_h : Float64,
        overhang : Float64,
        with_rooftop : Bool,
        rng : Rng,
      ) : Nil
        eaves_y = found_h + wall_h
        p_found.add_extruded_polygon(poly, 0.0, found_h, uv_scale: 0.35)
        p_wall.add_extruded_polygon(poly, found_h, wall_h, uv_scale: 0.25)

        rim_poly = expand_polygon(poly, Math.min(overhang * 0.35, 0.16))
        p_trim.add_extruded_polygon(rim_poly, eaves_y, cornice_h, uv_scale: 0.4)
        roof_y = eaves_y + cornice_h
        p_roof.add_extruded_polygon(poly, roof_y, 0.18, uv_scale: 0.3)

        if with_rooftop
          # Place a compact vent stack near the minimum-radius interior point (first concave corner/centroid blend)
          anchor = poly[0]
          cx = poly.sum(&.x) / poly.size
          cz = poly.sum(&.z) / poly.size
          vx = anchor.x * 0.35 + cx * 0.65 + rng.range(-0.25, 0.25)
          vz = anchor.z * 0.35 + cz * 0.65 + rng.range(-0.25, 0.25)
          p_metal.add_cylinder_y(vx, roof_y + 0.18, vz, 0.22, 0.22, rng.range(0.7, 1.3), 8)
        end
      end

      private def expand_polygon(poly : Array(Vec2), offset : Float64) : Array(Vec2)
        return poly if offset.abs < 1e-5
        cx = poly.sum(&.x) / poly.size
        cz = poly.sum(&.z) / poly.size
        poly.map do |point|
          dx = point.x - cx
          dz = point.z - cz
          len = Math.hypot(dx, dz)
          next point if len < 1e-6
          Vec2.new(point.x + (dx / len) * offset, point.z + (dz / len) * offset)
        end
      end

      private def emit_front_door(
        p_trim : Geometry::PrimitiveBuilder,
        p_door : Geometry::PrimitiveBuilder,
        depth : Float64,
        found_h : Float64,
        story_h : Float64,
      ) : Nil
        door_w = 1.15
        door_h = Math.min(2.25, story_h * 0.78)
        front_z = depth * 0.5 + 0.03
        p_trim.add_box(0.0, found_h + door_h * 0.5 + 0.05, front_z, door_w + 0.24, door_h + 0.10, 0.08)
        p_door.add_box_uv(0.0, found_h + door_h * 0.5, front_z + 0.02, door_w, door_h, 0.06, 0.5)
      end

      private def emit_windows(
        p_trim : Geometry::PrimitiveBuilder,
        p_glass : Geometry::PrimitiveBuilder,
        width : Float64,
        depth : Float64,
        found_h : Float64,
        stories : Int32,
        story_h : Float64,
        win_w : Float64,
        win_h : Float64,
        spacing : Float64,
        skip_ground_front_center : Bool,
      ) : Nil
        hw = width * 0.5
        hd = depth * 0.5

        nx = Math.max(1, ((width - 1.2) / spacing).floor.to_i32)
        nz = Math.max(1, ((depth - 1.2) / spacing).floor.to_i32)

        stories.times do |story_idx|
          cy = found_h + story_idx * story_h + story_h * 0.52

          # Front (+Z) and rear (-Z) facades
          [1.0, -1.0].each do |z_sgn|
            wz = z_sgn * (hd + 0.03)
            nx.times do |win_x|
              frac = nx == 1 ? 0.5 : win_x.to_f64 / (nx - 1)
              wx = -((width - 2.0) * 0.5) + frac * (width - 2.0)
              wx = 0.0 if nx == 1
              next if skip_ground_front_center && story_idx == 0 && z_sgn > 0.0 && wx.abs < 1.1
              emit_single_window(p_trim, p_glass, wx, cy, wz, win_w, win_h, along_x: true, outward: z_sgn)
            end
          end

          # Side (+X, -X) facades
          [1.0, -1.0].each do |x_sgn|
            wx = x_sgn * (hw + 0.03)
            nz.times do |win_z|
              frac = nz == 1 ? 0.5 : win_z.to_f64 / (nz - 1)
              wz = -((depth - 2.0) * 0.5) + frac * (depth - 2.0)
              wz = 0.0 if nz == 1
              emit_single_window(p_trim, p_glass, wx, cy, wz, win_w, win_h, along_x: false, outward: x_sgn)
            end
          end
        end
      end

      private def emit_single_window(
        p_trim : Geometry::PrimitiveBuilder,
        p_glass : Geometry::PrimitiveBuilder,
        cx : Float64,
        cy : Float64,
        cz : Float64,
        w : Float64,
        h : Float64,
        along_x : Bool,
        outward : Float64,
      ) : Nil
        frame_t = 0.07
        glass_off = outward * 0.018
        if along_x
          p_trim.add_box(cx, cy - h * 0.5 - frame_t * 0.5, cz, w + 0.18, frame_t * 1.4, 0.10)
          p_trim.add_box(cx, cy + h * 0.5 + frame_t * 0.5, cz, w + 0.16, frame_t * 1.2, 0.08)
          p_trim.add_box(cx - w * 0.5 - frame_t * 0.5, cy, cz, frame_t, h, 0.06)
          p_trim.add_box(cx + w * 0.5 + frame_t * 0.5, cy, cz, frame_t, h, 0.06)
          p_glass.add_box_uv(cx, cy, cz + glass_off, w, h, 0.04, 0.5)
        else
          p_trim.add_box(cx, cy - h * 0.5 - frame_t * 0.5, cz, 0.10, frame_t * 1.4, w + 0.18)
          p_trim.add_box(cx, cy + h * 0.5 + frame_t * 0.5, cz, 0.08, frame_t * 1.2, w + 0.16)
          p_trim.add_box(cx, cy, cz - w * 0.5 - frame_t * 0.5, 0.06, h, frame_t)
          p_trim.add_box(cx, cy, cz + w * 0.5 + frame_t * 0.5, 0.06, h, frame_t)
          p_glass.add_box_uv(cx + glass_off, cy, cz, 0.04, h, w, 0.5)
        end
      end

      private def emit_flat_rooftop_units(
        p_metal : Geometry::PrimitiveBuilder,
        p_trim : Geometry::PrimitiveBuilder,
        width : Float64,
        depth : Float64,
        roof_y : Float64,
        rng : Rng,
      ) : Nil
        # Main HVAC unit
        ux = rng.range(-width * 0.22, width * 0.22)
        uz = rng.range(-depth * 0.22, depth * 0.22)
        p_metal.add_box_uv(ux, roof_y + 0.45, uz, 1.5, 0.90, 1.2, 0.5)
        p_trim.add_cylinder_y(ux - width * 0.18, roof_y, uz + depth * 0.14, 0.16, 0.16, 0.85, 8)
      end

      private def emit_gable_roof(
        p_wall : Geometry::PrimitiveBuilder,
        p_roof : Geometry::PrimitiveBuilder,
        p_trim : Geometry::PrimitiveBuilder,
        p_found : Geometry::PrimitiveBuilder,
        width : Float64,
        depth : Float64,
        eaves_y : Float64,
        overhang : Float64,
        with_rooftop : Bool,
        rng : Rng,
      ) : Nil
        ridge_h = (width * 0.30).clamp(1.2, 4.2)
        ridge_y = eaves_y + ridge_h
        hw = width * 0.5
        hd = depth * 0.5
        ohw = hw + overhang
        ohd = hd + overhang

        # Front (+Z) and rear (-Z) gable wall triangles
        p_wall.add_triangle_flat(Vec3.new(-hw, eaves_y, hd), Vec3.new(hw, eaves_y, hd), Vec3.new(0.0, ridge_y, hd))
        p_wall.add_triangle_flat(Vec3.new(hw, eaves_y, -hd), Vec3.new(-hw, eaves_y, -hd), Vec3.new(0.0, ridge_y, -hd))

        # Left (-X) and right (+X) pitched roof planes with eaves overhang
        p_roof.add_quad_flat(
          Vec3.new(-ohw, eaves_y, ohd), Vec3.new(0.0, ridge_y, ohd),
          Vec3.new(0.0, ridge_y, -ohd), Vec3.new(-ohw, eaves_y, -ohd),
          0.0, 1.0, 0.0, 0.0, 3.0, 0.0, 3.0, 1.0
        )
        p_roof.add_quad_flat(
          Vec3.new(0.0, ridge_y, ohd), Vec3.new(ohw, eaves_y, ohd),
          Vec3.new(ohw, eaves_y, -ohd), Vec3.new(0.0, ridge_y, -ohd),
          0.0, 0.0, 0.0, 1.0, 3.0, 1.0, 3.0, 0.0
        )

        # Fascia trim border at eaves
        p_trim.add_box(-ohw, eaves_y - 0.06, 0.0, 0.10, 0.14, ohd * 2.0)
        p_trim.add_box(ohw, eaves_y - 0.06, 0.0, 0.10, 0.14, ohd * 2.0)

        if with_rooftop && width >= 4.0 && depth >= 4.0
          cx = rng.chance?(0.5) ? -width * 0.22 : width * 0.22
          cz = rng.range(-depth * 0.26, depth * 0.26)
          chim_top = ridge_y + 0.65
          chim_h = chim_top - eaves_y
          p_found.add_box_uv(cx, eaves_y + chim_h * 0.5, cz, 0.68, chim_h, 0.68, 0.5)
          p_trim.add_box(cx, chim_top + 0.05, cz, 0.78, 0.10, 0.78)
        end
      end

      private def emit_hip_roof(
        p_roof : Geometry::PrimitiveBuilder,
        p_trim : Geometry::PrimitiveBuilder,
        p_found : Geometry::PrimitiveBuilder,
        width : Float64,
        depth : Float64,
        eaves_y : Float64,
        overhang : Float64,
        with_rooftop : Bool,
        rng : Rng,
      ) : Nil
        min_span = Math.min(width, depth)
        ridge_h = (min_span * 0.30).clamp(1.1, 4.0)
        ridge_y = eaves_y + ridge_h
        ohw = width * 0.5 + overhang
        ohd = depth * 0.5 + overhang

        # Corner eaves vertices
        fl = Vec3.new(-ohw, eaves_y, ohd)
        fr = Vec3.new(ohw, eaves_y, ohd)
        br = Vec3.new(ohw, eaves_y, -ohd)
        bl = Vec3.new(-ohw, eaves_y, -ohd)

        if depth >= width
          ridge_half = Math.max(0.25, (depth - width) * 0.5 + overhang * 0.2)
          rf = Vec3.new(0.0, ridge_y, ridge_half)
          rb = Vec3.new(0.0, ridge_y, -ridge_half)
          p_roof.add_triangle_flat(fl, fr, rf, 0.0, 0.0, 2.0, 0.0, 1.0, 1.5)
          p_roof.add_triangle_flat(br, bl, rb, 0.0, 0.0, 2.0, 0.0, 1.0, 1.5)
          p_roof.add_quad_flat(fr, br, rb, rf, 0.0, 0.0, 3.0, 0.0, 2.5, 1.5, 0.5, 1.5)
          p_roof.add_quad_flat(bl, fl, rf, rb, 0.0, 0.0, 3.0, 0.0, 2.5, 1.5, 0.5, 1.5)
        else
          ridge_half = Math.max(0.25, (width - depth) * 0.5 + overhang * 0.2)
          rl = Vec3.new(-ridge_half, ridge_y, 0.0)
          rr = Vec3.new(ridge_half, ridge_y, 0.0)
          p_roof.add_triangle_flat(fr, br, rr, 0.0, 0.0, 2.0, 0.0, 1.0, 1.5)
          p_roof.add_triangle_flat(bl, fl, rl, 0.0, 0.0, 2.0, 0.0, 1.0, 1.5)
          p_roof.add_quad_flat(fl, fr, rr, rl, 0.0, 0.0, 3.0, 0.0, 2.5, 1.5, 0.5, 1.5)
          p_roof.add_quad_flat(br, bl, rl, rr, 0.0, 0.0, 3.0, 0.0, 2.5, 1.5, 0.5, 1.5)
        end

        # Continuous perimeter fascia
        p_trim.add_box(0.0, eaves_y - 0.06, ohd, ohw * 2.0, 0.14, 0.10)
        p_trim.add_box(0.0, eaves_y - 0.06, -ohd, ohw * 2.0, 0.14, 0.10)
        p_trim.add_box(-ohw, eaves_y - 0.06, 0.0, 0.10, 0.14, ohd * 2.0)
        p_trim.add_box(ohw, eaves_y - 0.06, 0.0, 0.10, 0.14, ohd * 2.0)

        if with_rooftop
          cx = rng.range(-width * 0.12, width * 0.12)
          cz = rng.range(-depth * 0.12, depth * 0.12)
          chim_top = ridge_y + 0.55
          chim_h = chim_top - eaves_y
          p_found.add_box_uv(cx, eaves_y + chim_h * 0.5, cz, 0.62, chim_h, 0.62, 0.5)
          p_trim.add_box(cx, chim_top + 0.05, cz, 0.72, 0.10, 0.72)
        end
      end

      private def emit_front_porch(
        p_found : Geometry::PrimitiveBuilder,
        p_trim : Geometry::PrimitiveBuilder,
        p_roof : Geometry::PrimitiveBuilder,
        width : Float64,
        depth : Float64,
        found_h : Float64,
        with_stairs : Bool = true,
      ) : Nil
        pw = (width * 0.48).clamp(2.4, 5.0)
        pd = 1.65
        pz = depth * 0.5 + pd * 0.5
        p_found.add_box(0.0, found_h * 0.5, pz, pw, found_h, pd)
        p_trim.add_box(0.0, found_h + 0.05, pz, pw + 0.10, 0.10, pd + 0.10)
        [-pw * 0.42, pw * 0.42].each do |post_x|
          p_trim.add_box(post_x, found_h + 1.32, depth * 0.5 + pd - 0.14, 0.14, 2.50, 0.14)
        end
        p_roof.add_box(0.0, found_h + 2.64, pz + 0.08, pw + 0.36, 0.14, pd + 0.28)
        if with_stairs
          p_found.add_stairs(0.0, 0.0, depth * 0.5 + pd, pw * 0.52, found_h, 0.95, steps: 4, facing_z: 1.0)
        end
      end
    end
  end
end
