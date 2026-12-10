module Crystalline
  module Generators
    # Synthesizes multi-order recursive deciduous trees, tiered whorl conifers, and multi-stem shrubs with foliage frond cards.
    module Tree
      extend self

      def build(recipe : Recipe) : Geometry::MeshDocument
        doc = Geometry::MeshDocument.new(recipe.name)
        m_bark = doc.add_material(Geometry::PbrMaterial.new(
          "TreeBark", MathUtil.srgb_to_linear(0.32, 0.24, 0.18), 0.0, 0.90
        ))
        m_leaf = doc.add_material(Geometry::PbrMaterial.new(
          "TreeFoliage", MathUtil.srgb_to_linear(0.22, 0.44, 0.18), 0.0, 0.62, double_sided: true
        ))
        p_bark = doc.primitive(m_bark)
        p_leaf = doc.primitive(m_leaf)

        style = recipe.string_param("style", "deciduous").downcase
        default_height = style == "shrub" ? 1.8 : 8.5
        height = recipe.float_param("height", default_height).clamp(0.8, 40.0)
        default_trunk = style == "shrub" ? 0.07 : 0.26
        trunk_r = recipe.float_param("trunk_radius", default_trunk).clamp(0.03, 2.0)
        spread = recipe.float_param("spread", 0.54).clamp(0.2, 1.0)
        crown_scale = recipe.float_param("crown_density", 1.0).clamp(0.4, 2.0)
        rng = Rng.new(recipe.seed ^ 0x5452_4545_u64)

        case style
        when "deciduous"
          n_limbs = recipe.int_param("scaffold_limbs", 5).clamp(2, 10)
          max_ord = recipe.int_param("max_order", 3).clamp(1, 4)
          build_deciduous(p_bark, p_leaf, height, trunk_r, n_limbs, max_ord, spread, crown_scale, rng)
        when "conifer", "pine", "spruce"
          whorl_tiers = recipe.int_param("whorl_tiers", 7).clamp(3, 14)
          build_conifer(p_bark, p_leaf, height, trunk_r, whorl_tiers, spread, crown_scale, rng)
        when "shrub", "bush"
          stems = recipe.int_param("scaffold_limbs", 6).clamp(3, 12)
          build_shrub(p_bark, p_leaf, height, trunk_r, stems, spread, crown_scale, rng)
        else
          raise GeneratorError.new("Unsupported tree style '#{style}' (expected deciduous, conifer, or shrub)")
        end

        doc
      end

      private def build_deciduous(
        p_bark : Geometry::PrimitiveBuilder,
        p_leaf : Geometry::PrimitiveBuilder,
        height : Float64,
        trunk_r : Float64,
        n_limbs : Int32,
        max_ord : Int32,
        spread : Float64,
        crown_scale : Float64,
        rng : Rng,
      ) : Nil
        sc = height / 8.5
        trunk_pts = [
          Vec3.new(0.0, -0.25, 0.0),
          Vec3.new(rng.range(-0.12, 0.12) * sc, 1.15 * sc, rng.range(-0.12, 0.12) * sc),
          Vec3.new(rng.range(-0.14, 0.14) * sc, 2.35 * sc, rng.range(-0.14, 0.14) * sc),
          Vec3.new(rng.range(-0.08, 0.08) * sc, 3.60 * sc, rng.range(-0.08, 0.08) * sc),
        ]
        trunk_rads = [trunk_r, trunk_r * 0.78, trunk_r * 0.60, trunk_r * 0.42]
        p_bark.add_swept_tube(trunk_pts, trunk_rads, 7, substeps: 2, root_flare: true, cap_top: true)

        sprays = [] of {Vec3, Vec3, Float64}
        n_limbs.times do |i|
          ang = i * 2.39996 + rng.range(-0.18, 0.18)
          origin = Vec3.new(Math.cos(ang) * trunk_r * 0.35, (2.35 + (i.to_f64 / n_limbs) * 1.2) * sc, Math.sin(ang) * trunk_r * 0.35)
          dir = Vec3.new(Math.cos(ang) * 0.76, 0.58 + rng.range(-0.08, 0.12), Math.sin(ang) * 0.76).normalized
          b_len = rng.range(2.2, 2.9) * sc
          emit_bough(p_bark, sprays, origin, dir, b_len, trunk_r * 0.38, 1, max_ord, rng.next_u64, spread)
        end

        [-1.0, 1.0].each_with_index do |sgn, limb_idx|
          ang = 0.65 + limb_idx * 2.95 + rng.range(-0.2, 0.2)
          ldir = Vec3.new(Math.cos(ang) * 0.30 * sgn, 0.94, Math.sin(ang) * 0.30).normalized
          emit_bough(p_bark, sprays, trunk_pts.last, ldir, rng.range(2.9, 3.4) * sc, trunk_r * 0.36, 1, max_ord, rng.next_u64, spread)
        end

        frond_sz = 1.05 * Math.sqrt(sc) * crown_scale
        sprays.each do |pos, dir, size_mult|
          emit_foliage_cluster(p_leaf, pos, dir, frond_sz * size_mult, rng)
        end
      end

      private def build_conifer(
        p_bark : Geometry::PrimitiveBuilder,
        p_leaf : Geometry::PrimitiveBuilder,
        height : Float64,
        trunk_r : Float64,
        whorl_tiers : Int32,
        spread : Float64,
        crown_scale : Float64,
        rng : Rng,
      ) : Nil
        trunk_pts = [
          Vec3.new(0.0, -0.25, 0.0),
          Vec3.new(rng.range(-0.06, 0.06), height * 0.32, rng.range(-0.06, 0.06)),
          Vec3.new(rng.range(-0.06, 0.06), height * 0.66, rng.range(-0.06, 0.06)),
          Vec3.new(0.0, height * 0.96, 0.0),
        ]
        trunk_rads = [trunk_r, trunk_r * 0.70, trunk_r * 0.38, Math.max(0.025, trunk_r * 0.12)]
        p_bark.add_swept_tube(trunk_pts, trunk_rads, 7, substeps: 2, root_flare: true, cap_top: true)

        sc = height / 8.5
        frond_sz = 0.85 * Math.sqrt(sc) * crown_scale

        whorl_tiers.times do |tier|
          t_h = whorl_tiers > 1 ? tier.to_f64 / (whorl_tiers - 1) : 0.0
          tier_y = height * (0.22 + 0.68 * t_h)
          n_branches = (6.0 - 2.5 * t_h).round.to_i32.clamp(3, 7)
          tier_len = (1.0 - 0.72 * t_h) * height * 0.32 * (0.7 + spread * 0.6)
          base_r = Math.max(0.015, trunk_r * 0.24 * (1.0 - 0.6 * t_h))

          n_branches.times do |branch_idx|
            ang = tier * 0.75 + (branch_idx.to_f64 / n_branches) * Math::PI * 2.0 + rng.range(-0.18, 0.18)
            rx = Math.cos(ang)
            rz = Math.sin(ang)
            p0 = Vec3.new(rx * trunk_r * 0.25, tier_y, rz * trunk_r * 0.25)
            p1 = Vec3.new(rx * tier_len * 0.52, tier_y - tier_len * 0.14, rz * tier_len * 0.52)
            p2 = Vec3.new(rx * tier_len, tier_y - tier_len * 0.08 + 0.08, rz * tier_len)
            p_bark.add_swept_tube([p0, p1, p2], [base_r, base_r * 0.6, Math.max(0.010, base_r * 0.25)], 4, substeps: 1, cap_top: true)

            bdir = Vec3.new(rx, 0.12, rz).normalized
            emit_foliage_cluster(p_leaf, p1, bdir, frond_sz * 0.78, rng)
            emit_foliage_cluster(p_leaf, p2, bdir, frond_sz * 0.92, rng)
          end
        end

        emit_foliage_cluster(p_leaf, Vec3.new(0.0, height * 0.94, 0.0), Vec3.new(0.0, 1.0, 0.0), frond_sz * 0.85, rng)
      end

      private def build_shrub(
        p_bark : Geometry::PrimitiveBuilder,
        p_leaf : Geometry::PrimitiveBuilder,
        height : Float64,
        trunk_r : Float64,
        stems : Int32,
        spread : Float64,
        crown_scale : Float64,
        rng : Rng,
      ) : Nil
        frond_sz = Math.max(0.45, height * 0.42) * crown_scale
        stems.times do |i|
          ang = (i.to_f64 / stems) * Math::PI * 2.0 + rng.range(-0.25, 0.25)
          reach = height * (0.55 + spread * 0.55) * rng.range(0.85, 1.15)
          p0 = Vec3.new(Math.cos(ang) * 0.05, -0.08, Math.sin(ang) * 0.05)
          p1 = Vec3.new(Math.cos(ang) * reach * 0.5, height * rng.range(0.42, 0.60), Math.sin(ang) * reach * 0.5)
          p2 = Vec3.new(Math.cos(ang) * reach, height * rng.range(0.75, 0.98), Math.sin(ang) * reach)
          p_bark.add_swept_tube([p0, p1, p2], [trunk_r, trunk_r * 0.65, Math.max(0.012, trunk_r * 0.30)], 4, substeps: 1, cap_top: true)

          sdir = (p2 - p1).normalized
          emit_foliage_cluster(p_leaf, p1, sdir, frond_sz * 0.82, rng)
          emit_foliage_cluster(p_leaf, p2, (sdir + Vec3.new(0.0, 0.3, 0.0)).normalized, frond_sz, rng)
        end
        emit_foliage_cluster(p_leaf, Vec3.new(0.0, height * 0.85, 0.0), Vec3.new(0.0, 1.0, 0.0), frond_sz * 0.9, rng)
      end

      private def emit_bough(
        p_bark : Geometry::PrimitiveBuilder,
        sprays : Array({Vec3, Vec3, Float64}),
        origin : Vec3,
        dir : Vec3,
        length : Float64,
        r_base : Float64,
        order : Int32,
        max_order : Int32,
        seed : UInt64,
        spread : Float64,
      ) : Nil
        rng = Rng.new(seed)
        fwd = dir.normalized
        ref = fwd.y.abs < 0.9 ? Vec3.new(0.0, 1.0, 0.0) : Vec3.new(1.0, 0.0, 0.0)
        right = fwd.cross(ref).normalized
        b_up = right.cross(fwd).normalized

        wander = 0.14
        p1 = origin + fwd * (length * 0.48) + right * (rng.range(-wander, wander) * length) +
             b_up * (rng.range(-0.06, 0.08) * length) + Vec3.new(0.0, 0.14 * length, 0.0)
        p2 = origin + fwd * length + right * (rng.range(-wander, wander) * length) +
             Vec3.new(0.0, 0.24 * length, 0.0)
        ctrl = [origin, p1, p2]
        rads = [r_base, r_base * 0.66, Math.max(r_base * 0.38, 0.010)]
        segs = order == 1 ? 5 : (order == 2 ? 4 : 3)
        p_bark.add_swept_tube(ctrl, rads, segs, substeps: 1, cap_top: order >= max_order)

        end_dir = (p2 - p1).normalized
        if order >= max_order
          sprays << {p2, end_dir, 1.0}
          sprays << {p1, (end_dir + right * 0.35).normalized, 0.85}
          return
        end

        sprays << {p1, (end_dir + Vec3.new(0.0, 0.22, 0.0)).normalized, 0.78} if order == 1
        e_ref = end_dir.y.abs < 0.9 ? Vec3.new(0.0, 1.0, 0.0) : Vec3.new(1.0, 0.0, 0.0)
        e_right = end_dir.cross(e_ref).normalized

        children = order == 1 ? [{0.46, -1.0, 0.62}, {0.96, -0.55, 0.66}, {0.96, 0.60, 0.64}] : [{0.96, -0.75, 0.64}, {0.96, 0.75, 0.62}]
        children.each do |t_pos, lat_sgn, ratio|
          spawn_pt = t_pos < 0.7 ? p1 : p2
          cdir = (end_dir + e_right * (lat_sgn * spread) + Vec3.new(0.0, rng.range(0.14, 0.32), 0.0)).normalized
          emit_bough(
            p_bark, sprays, spawn_pt, cdir,
            length * ratio * rng.range(0.90, 1.10),
            Math.max(r_base * 0.58, 0.014),
            order + 1, max_order, rng.next_u64, spread * 0.90
          )
        end
      end

      private def emit_foliage_cluster(
        p_leaf : Geometry::PrimitiveBuilder,
        pos : Vec3,
        dir : Vec3,
        size : Float64,
        rng : Rng,
      ) : Nil
        g = dir.normalized
        ref = g.y.abs < 0.9 ? Vec3.new(0.0, 1.0, 0.0) : Vec3.new(1.0, 0.0, 0.0)
        r = g.cross(ref).normalized
        u = r.cross(g).normalized

        3.times do |i|
          yaw = (i - 1) * 0.95 + rng.range(-0.25, 0.25)
          f_dir = (g * Math.cos(yaw) + r * Math.sin(yaw) + u * rng.range(-0.22, 0.28)).normalized
          f_side = (r * Math.cos(yaw) - g * Math.sin(yaw)).normalized
          tip = pos + f_dir * (size * 1.15)
          left = pos + f_dir * (size * 0.52) - f_side * (size * 0.48) + u * (size * 0.14)
          right = pos + f_dir * (size * 0.52) + f_side * (size * 0.48) + u * (size * 0.14)
          p_leaf.add_quad_flat(pos, right, tip, left, 0.5, 0.0, 1.0, 0.5, 0.5, 1.0, 0.0, 0.5)
        end
      end
    end
  end
end
