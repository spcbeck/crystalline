module Crystalline
  module Geometry
    # PBR material descriptor targeting glTF 2.0 `pbrMetallicRoughness`.
    struct PbrMaterial
      getter name : String
      getter base_color : {Float64, Float64, Float64, Float64}
      getter metallic : Float64
      getter roughness : Float64
      getter emissive : {Float64, Float64, Float64}?
      getter? double_sided : Bool

      def initialize(
        @name : String,
        @base_color : {Float64, Float64, Float64, Float64} = {0.8, 0.8, 0.8, 1.0},
        @metallic : Float64 = 0.0,
        @roughness : Float64 = 0.75,
        @emissive : {Float64, Float64, Float64}? = nil,
        @double_sided : Bool = false,
      )
      end
    end

    # Accumulates indexed triangle geometry (positions, normals, UVs, optional UV2) for a single material surface.
    class PrimitiveBuilder
      getter material_index : Int32
      getter positions = [] of Float32
      getter normals = [] of Float32
      getter uvs = [] of Float32
      getter uv2s = [] of Float32
      getter indices = [] of UInt32
      getter vertex_count : Int32 = 0

      def initialize(@material_index : Int32)
      end

      def has_uv2? : Bool
        !@uv2s.empty? && @uv2s.size == @vertex_count * 2
      end

      def replace_geometry!(
        positions : Array(Float32),
        normals : Array(Float32),
        uvs : Array(Float32),
        uv2s : Array(Float32),
        indices : Array(UInt32),
      ) : Nil
        @positions = positions
        @normals = normals
        @uvs = uvs
        @uv2s = uv2s
        @indices = indices
        @vertex_count = positions.size // 3
      end

      def empty? : Bool
        @indices.empty?
      end

      def triangle_count : Int32
        @indices.size // 3
      end

      def add_vertex(pos : Vec3, nrm : Vec3, u : Float64 = 0.0, v : Float64 = 0.0) : UInt32
        unit_n = nrm.normalized
        @positions << pos.x.to_f32 << pos.y.to_f32 << pos.z.to_f32
        @normals << unit_n.x.to_f32 << unit_n.y.to_f32 << unit_n.z.to_f32
        @uvs << u.to_f32 << v.to_f32
        idx = @vertex_count.to_u32
        @vertex_count += 1
        idx
      end

      def add_triangle_idx(i0 : UInt32, i1 : UInt32, i2 : UInt32) : Nil
        @indices << i0 << i1 << i2
      end

      def add_triangle_flat(
        a : Vec3, b : Vec3, c : Vec3,
        u0 : Float64 = 0.0, v0 : Float64 = 0.0,
        u1 : Float64 = 1.0, v1 : Float64 = 0.0,
        u2 : Float64 = 0.5, v2 : Float64 = 1.0,
      ) : Nil
        cross = (b - a).cross(c - a)
        return if cross.length < 1e-8
        nrm = cross.normalized
        i0 = add_vertex(a, nrm, u0, v0)
        i1 = add_vertex(b, nrm, u1, v1)
        i2 = add_vertex(c, nrm, u2, v2)
        add_triangle_idx(i0, i1, i2)
      end

      def add_quad_flat(
        a : Vec3, b : Vec3, c : Vec3, d : Vec3,
        u0 : Float64 = 0.0, v0 : Float64 = 0.0,
        u1 : Float64 = 1.0, v1 : Float64 = 0.0,
        u2 : Float64 = 1.0, v2 : Float64 = 1.0,
        u3 : Float64 = 0.0, v3 : Float64 = 1.0,
      ) : Nil
        cross = (b - a).cross(c - a)
        return if cross.length < 1e-8
        nrm = cross.normalized
        i0 = add_vertex(a, nrm, u0, v0)
        i1 = add_vertex(b, nrm, u1, v1)
        i2 = add_vertex(c, nrm, u2, v2)
        i3 = add_vertex(d, nrm, u3, v3)
        add_triangle_idx(i0, i1, i2)
        add_triangle_idx(i0, i2, i3)
      end

      def add_box(cx : Float64, cy : Float64, cz : Float64, sx : Float64, sy : Float64, sz : Float64) : Nil
        add_oriented_box(cx, cy, cz, 1.0, 0.0, 0.0, 1.0, sx, sy, sz)
      end

      # Emits an axis-aligned box with uniform world-space UVs scaled by `uv_scale`.
      def add_box_uv(
        cx : Float64, cy : Float64, cz : Float64,
        sx : Float64, sy : Float64, sz : Float64,
        uv_scale : Float64 = 0.25,
      ) : Nil
        emit_oriented_box(cx, cy, cz, 1.0, 0.0, 0.0, 1.0, sx, sy, sz, uv_scale)
      end

      def add_oriented_box(
        cx : Float64, cy : Float64, cz : Float64,
        ux : Float64, uz : Float64,
        nx : Float64, nz : Float64,
        sx : Float64, sy : Float64, sz : Float64,
      ) : Nil
        emit_oriented_box(cx, cy, cz, ux, uz, nx, nz, sx, sy, sz, nil)
      end

      private def emit_oriented_box(
        cx : Float64, cy : Float64, cz : Float64,
        ux : Float64, uz : Float64,
        nx : Float64, nz : Float64,
        sx : Float64, sy : Float64, sz : Float64,
        uv_scale : Float64?,
      ) : Nil
        return if sx <= 1e-5 || sy <= 1e-5 || sz <= 1e-5
        hx = sx * 0.5
        hy = sy * 0.5
        hz = sz * 0.5
        right = Vec3.new(ux * hx, 0.0, uz * hx)
        fwd = Vec3.new(nx * hz, 0.0, nz * hz)
        base = Vec3.new(cx, cy - hy, cz)
        top = Vec3.new(cx, cy + hy, cz)

        f_bl = base - right + fwd
        f_br = base + right + fwd
        b_br = base + right - fwd
        b_bl = base - right - fwd
        f_tl = top - right + fwd
        f_tr = top + right + fwd
        b_tr = top + right - fwd
        b_tl = top - right - fwd

        if sc = uv_scale
          ux_s = sx * sc
          uy_s = sy * sc
          uz_s = sz * sc
          add_quad_flat(f_bl, f_br, f_tr, f_tl, 0.0, 0.0, ux_s, 0.0, ux_s, uy_s, 0.0, uy_s)
          add_quad_flat(b_br, b_bl, b_tl, b_tr, 0.0, 0.0, ux_s, 0.0, ux_s, uy_s, 0.0, uy_s)
          add_quad_flat(f_br, b_br, b_tr, f_tr, 0.0, 0.0, uz_s, 0.0, uz_s, uy_s, 0.0, uy_s)
          add_quad_flat(b_bl, f_bl, f_tl, b_tl, 0.0, 0.0, uz_s, 0.0, uz_s, uy_s, 0.0, uy_s)
          add_quad_flat(f_tl, f_tr, b_tr, b_tl, 0.0, 0.0, ux_s, 0.0, ux_s, uz_s, 0.0, uz_s)
          add_quad_flat(b_bl, b_br, f_br, f_bl, 0.0, 0.0, ux_s, 0.0, ux_s, uz_s, 0.0, uz_s)
        else
          add_quad_flat(f_bl, f_br, f_tr, f_tl)
          add_quad_flat(b_br, b_bl, b_tl, b_tr)
          add_quad_flat(f_br, b_br, b_tr, f_tr)
          add_quad_flat(b_bl, f_bl, f_tl, b_tl)
          add_quad_flat(f_tl, f_tr, b_tr, b_tl)
          add_quad_flat(b_bl, b_br, f_br, f_bl)
        end
      end

      def add_cylinder_y(
        cx : Float64, y0 : Float64, cz : Float64,
        r_bot : Float64, r_top : Float64, height : Float64,
        segs : Int32 = 8,
      ) : Nil
        return if height <= 1e-5 || (r_bot <= 1e-5 && r_top <= 1e-5)
        s = Math.max(segs, 3)
        y1 = y0 + height
        c_bot = Vec3.new(cx, y0, cz)
        c_top = Vec3.new(cx, y1, cz)

        s.times do |i|
          a0 = (i.to_f64 / s) * Math::PI * 2.0
          a1 = ((i + 1).to_f64 / s) * Math::PI * 2.0
          u0 = i.to_f64 / s
          u1 = (i + 1).to_f64 / s
          b0 = Vec3.new(cx + Math.cos(a0) * r_bot, y0, cz + Math.sin(a0) * r_bot)
          b1 = Vec3.new(cx + Math.cos(a1) * r_bot, y0, cz + Math.sin(a1) * r_bot)
          t0 = Vec3.new(cx + Math.cos(a0) * r_top, y1, cz + Math.sin(a0) * r_top)
          t1 = Vec3.new(cx + Math.cos(a1) * r_top, y1, cz + Math.sin(a1) * r_top)

          add_quad_flat(b1, b0, t0, t1, u1, 0.0, u0, 0.0, u0, 1.0, u1, 1.0)
          add_triangle_flat(c_top, t1, t0) if r_top > 1e-4
          add_triangle_flat(c_bot, b0, b1) if r_bot > 1e-4
        end
      end

      # Revolves a `{radius, y}` 2D profile around the vertical Y axis at `(cx, cz)`.
      def add_lathe(
        profile : Array({Float64, Float64}),
        cx : Float64 = 0.0,
        cz : Float64 = 0.0,
        segs : Int32 = 12,
        uv_scale : Float64 = 0.5,
        cap_bottom : Bool = true,
        cap_top : Bool = true,
      ) : Nil
        return if profile.size < 2
        s = Math.max(segs, 3)

        arc = 0.0
        (profile.size - 1).times do |band|
          r0, y0 = profile[band]
          r1, y1 = profile[band + 1]
          dr = r1 - r0
          dy = y1 - y0
          seg_len = Math.hypot(dr, dy)
          next if seg_len < 1e-6

          v0 = arc * uv_scale
          v1 = (arc + seg_len) * uv_scale
          arc += seg_len

          b_idx = [] of UInt32
          t_idx = [] of UInt32
          (s + 1).times do |i|
            u = i.to_f64 / s
            ang = u * Math::PI * 2.0
            ca = Math.cos(ang)
            sa = Math.sin(ang)
            nrm = Vec3.new(dy * ca, -dr, dy * sa).normalized
            p0 = Vec3.new(cx + r0 * ca, y0, cz + r0 * sa)
            p1 = Vec3.new(cx + r1 * ca, y1, cz + r1 * sa)
            b_idx << add_vertex(p0, nrm, u, v0)
            t_idx << add_vertex(p1, nrm, u, v1)
          end

          s.times do |i|
            if r0 < 1e-5 && r1 >= 1e-5
              add_triangle_idx(b_idx[i + 1], t_idx[i], t_idx[i + 1])
            elsif r1 < 1e-5 && r0 >= 1e-5
              add_triangle_idx(b_idx[i + 1], b_idx[i], t_idx[i])
            elsif r0 >= 1e-5 && r1 >= 1e-5
              add_triangle_idx(b_idx[i + 1], b_idx[i], t_idx[i])
              add_triangle_idx(b_idx[i + 1], t_idx[i], t_idx[i + 1])
            end
          end
        end

        if cap_bottom && profile.first[0] > 1e-4
          r_bot, y_bot = profile.first
          c_bot = Vec3.new(cx, y_bot, cz)
          s.times do |i|
            a0 = (i.to_f64 / s) * Math::PI * 2.0
            a1 = ((i + 1).to_f64 / s) * Math::PI * 2.0
            b0 = Vec3.new(cx + Math.cos(a0) * r_bot, y_bot, cz + Math.sin(a0) * r_bot)
            b1 = Vec3.new(cx + Math.cos(a1) * r_bot, y_bot, cz + Math.sin(a1) * r_bot)
            add_triangle_flat(c_bot, b0, b1)
          end
        end

        if cap_top && profile.last[0] > 1e-4
          r_top, y_top = profile.last
          c_top = Vec3.new(cx, y_top, cz)
          s.times do |i|
            a0 = (i.to_f64 / s) * Math::PI * 2.0
            a1 = ((i + 1).to_f64 / s) * Math::PI * 2.0
            t0 = Vec3.new(cx + Math.cos(a0) * r_top, y_top, cz + Math.sin(a0) * r_top)
            t1 = Vec3.new(cx + Math.cos(a1) * r_top, y_top, cz + Math.sin(a1) * r_top)
            add_triangle_flat(c_top, t1, t0)
          end
        end
      end

      # Recomputes area-weighted smooth unit normals across co-located vertices quantized at `quantize`.
      def recompute_smooth_normals!(quantize : Float64 = 1e-4) : Nil
        return if @indices.empty?
        q = Math.max(quantize, 1e-6)
        accum = Hash({Int64, Int64, Int64}, Vec3).new

        idx = 0
        while idx + 2 < @indices.size
          i0 = @indices[idx].to_i32
          i1 = @indices[idx + 1].to_i32
          i2 = @indices[idx + 2].to_i32
          p0 = Vec3.new(@positions[i0 * 3].to_f64, @positions[i0 * 3 + 1].to_f64, @positions[i0 * 3 + 2].to_f64)
          p1 = Vec3.new(@positions[i1 * 3].to_f64, @positions[i1 * 3 + 1].to_f64, @positions[i1 * 3 + 2].to_f64)
          p2 = Vec3.new(@positions[i2 * 3].to_f64, @positions[i2 * 3 + 1].to_f64, @positions[i2 * 3 + 2].to_f64)
          face = (p1 - p0).cross(p2 - p0)
          {p0, p1, p2}.each do |pos|
            key = {(pos.x / q).round.to_i64, (pos.y / q).round.to_i64, (pos.z / q).round.to_i64}
            accum[key] = (accum[key]? || Vec3.new(0.0, 0.0, 0.0)) + face
          end
          idx += 3
        end

        @vertex_count.times do |v_idx|
          pos = Vec3.new(@positions[v_idx * 3].to_f64, @positions[v_idx * 3 + 1].to_f64, @positions[v_idx * 3 + 2].to_f64)
          key = {(pos.x / q).round.to_i64, (pos.y / q).round.to_i64, (pos.z / q).round.to_i64}
          if summed = accum[key]?
            nrm = summed.length > 1e-9 ? summed.normalized : Vec3.new(@normals[v_idx * 3].to_f64, @normals[v_idx * 3 + 1].to_f64, @normals[v_idx * 3 + 2].to_f64).normalized
            @normals[v_idx * 3] = nrm.x.to_f32
            @normals[v_idx * 3 + 1] = nrm.y.to_f32
            @normals[v_idx * 3 + 2] = nrm.z.to_f32
          end
        end
      end

      # Sweeps a closed, parallel-transported cylindrical tube along Catmull-Rom control points.
      def add_swept_tube(
        ctrl_pts : Array(Vec3),
        ctrl_rads : Array(Float64),
        segs : Int32 = 6,
        v_scale : Float64 = 0.5,
        u_tiles : Float64 = 1.0,
        substeps : Int32 = 2,
        root_flare : Bool = false,
        cap_top : Bool = true,
      ) : Nil
        return if ctrl_pts.size < 2 || ctrl_pts.size != ctrl_rads.size
        s_count = Math.max(segs, 3)
        pts = [] of Vec3
        rads = [] of Float64
        steps_per_seg = Math.max(substeps, 1)
        n_seg = ctrl_pts.size - 1

        n_seg.times do |i|
          p0 = ctrl_pts[Math.max(i - 1, 0)]
          p1 = ctrl_pts[i]
          p2 = ctrl_pts[i + 1]
          p3 = ctrl_pts[Math.min(i + 2, n_seg)]
          r1 = ctrl_rads[i]
          r2 = ctrl_rads[i + 1]
          steps_per_seg.times do |s|
            t = s.to_f64 / steps_per_seg
            pts << (steps_per_seg == 1 ? p1 : MathUtil.catmull_rom(p0, p1, p2, p3, t))
            rads << r1 + (r2 - r1) * t
          end
        end
        pts << ctrl_pts.last
        rads << ctrl_rads.last

        t_init = (pts[1] - pts[0]).normalized
        up_ref = t_init.y.abs < 0.9 ? Vec3.new(0.0, 1.0, 0.0) : Vec3.new(1.0, 0.0, 0.0)
        right = t_init.cross(up_ref).normalized
        fwd = right.cross(t_init).normalized

        rings = [] of Array(UInt32)
        arc_len = 0.0
        pts.each_with_index do |pos, k|
          arc_len += (pos - pts[k - 1]).length if k > 0
          tan = if k == 0
                  (pts[1] - pts[0]).normalized
                elsif k == pts.size - 1
                  (pts[k] - pts[k - 1]).normalized
                else
                  (pts[k + 1] - pts[k - 1]).normalized
                end
          if tan.length > 1e-6
            proj = right - tan * right.dot(tan)
            if proj.length > 1e-4
              right = proj.normalized
            else
              ref = tan.y.abs < 0.9 ? Vec3.new(0.0, 1.0, 0.0) : Vec3.new(1.0, 0.0, 0.0)
              right = tan.cross(ref).normalized
            end
            fwd = right.cross(tan).normalized
          end

          rad_base = rads[k]
          v_coord = arc_len * v_scale
          ring_idx = [] of UInt32
          (s_count + 1).times do |i|
            u_frac = i.to_f64 / s_count
            ang = u_frac * Math::PI * 2.0
            rad_dir = (right * Math.cos(ang) + fwd * Math.sin(ang)).normalized
            rad = rad_base
            if root_flare && pos.y < 0.72
              t_fl = 1.0 - ((pos.y + 0.35) / 1.07).clamp(0.0, 1.0)
              rad *= 1.0 + 0.44 * (t_fl ** 1.7) * (1.0 + 0.16 * Math.cos(ang * 5.0 + 0.4))
            end
            ring_idx << add_vertex(pos + rad_dir * rad, rad_dir, u_frac * u_tiles, v_coord)
          end
          rings << ring_idx
        end

        (rings.size - 1).times do |k|
          b_idx = rings[k]
          t_idx = rings[k + 1]
          s_count.times do |i|
            add_triangle_idx(b_idx[i], t_idx[i], t_idx[i + 1])
            add_triangle_idx(b_idx[i], t_idx[i + 1], b_idx[i + 1])
          end
        end

        if cap_top && rads.last > 0.008
          top_p = pts.last
          top_r = rads.last
          s_count.times do |i|
            a0 = (i.to_f64 / s_count) * Math::PI * 2.0
            a1 = ((i + 1).to_f64 / s_count) * Math::PI * 2.0
            c0 = top_p + (right * Math.cos(a0) + fwd * Math.sin(a0)) * top_r
            c1 = top_p + (right * Math.cos(a1) + fwd * Math.sin(a1)) * top_r
            add_triangle_flat(top_p, c1, c0)
          end
        end
      end

      # Extrudes a simple 2D XZ footprint polygon vertically from `y0` by `height` with ear-clipped top/bottom caps.
      def add_extruded_polygon(
        footprint : Array(Vec2),
        y0 : Float64,
        height : Float64,
        uv_scale : Float64 = 0.25,
        cap_top : Bool = true,
        cap_bottom : Bool = true,
      ) : Nil
        return if height <= 1e-5 || footprint.size < 3
        oriented = Polygon.orient_top_up(footprint)
        tris = Polygon.triangulate(oriented)
        y1 = y0 + height

        arc = 0.0
        n = oriented.size
        n.times do |i|
          a = oriented[i]
          b = oriented[(i + 1) % n]
          edge_len = (b - a).length
          next if edge_len < 1e-6

          u0 = arc * uv_scale
          u1 = (arc + edge_len) * uv_scale
          v_top = height * uv_scale
          arc += edge_len

          a_bot = Vec3.new(a.x, y0, a.z)
          b_bot = Vec3.new(b.x, y0, b.z)
          b_top = Vec3.new(b.x, y1, b.z)
          a_top = Vec3.new(a.x, y1, a.z)
          add_quad_flat(a_bot, b_bot, b_top, a_top, u0, 0.0, u1, 0.0, u1, v_top, u0, v_top)
        end

        if cap_top
          tris.each do |idx0, idx1, idx2|
            p0 = oriented[idx0]
            p1 = oriented[idx1]
            p2 = oriented[idx2]
            add_triangle_flat(
              Vec3.new(p0.x, y1, p0.z),
              Vec3.new(p1.x, y1, p1.z),
              Vec3.new(p2.x, y1, p2.z),
              p0.x * uv_scale, p0.z * uv_scale,
              p1.x * uv_scale, p1.z * uv_scale,
              p2.x * uv_scale, p2.z * uv_scale
            )
          end
        end

        if cap_bottom
          tris.each do |idx0, idx1, idx2|
            p0 = oriented[idx0]
            p1 = oriented[idx1]
            p2 = oriented[idx2]
            add_triangle_flat(
              Vec3.new(p0.x, y0, p0.z),
              Vec3.new(p2.x, y0, p2.z),
              Vec3.new(p1.x, y0, p1.z),
              p0.x * uv_scale, p0.z * uv_scale,
              p2.x * uv_scale, p2.z * uv_scale,
              p1.x * uv_scale, p1.z * uv_scale
            )
          end
        end
      end

      # Emits a grounded solid stair flight rising from `y0` to `y0 + height` over `run` along `facing_z` (`+1` or `-1`).
      def add_stairs(
        cx : Float64,
        y0 : Float64,
        z_start : Float64,
        width : Float64,
        height : Float64,
        run : Float64,
        steps : Int32 = 4,
        facing_z : Float64 = 1.0,
      ) : Nil
        return if width <= 1e-4 || height <= 1e-4 || run <= 1e-4
        n_steps = steps.clamp(1, 24)
        step_d = run / n_steps
        sgn = facing_z >= 0.0 ? 1.0 : -1.0

        n_steps.times do |i|
          step_h = height * ((n_steps - i).to_f64 / n_steps)
          cz = z_start + sgn * ((i + 0.5) * step_d)
          add_box(cx, y0 + step_h * 0.5, cz, width, step_h, step_d)
        end
      end
    end

    # Implicit physics collider volume attached to a generated `MeshDocument`.
    struct PhysicsCollider
      getter shape_type : String
      getter center : Vec3
      getter size : Vec3
      getter radius : Float64
      getter height : Float64
      getter mass : Float64?

      def initialize(
        @shape_type : String,
        @center : Vec3,
        @size : Vec3 = Vec3.new(1.0, 1.0, 1.0),
        @radius : Float64 = 0.5,
        @height : Float64 = 1.0,
        @mass : Float64? = nil,
      )
      end
    end

    # Multi-primitive mesh scene holding materials and primitive accumulators prior to GLB export.
    class MeshDocument
      getter name : String
      getter materials = [] of PbrMaterial
      getter primitives = [] of PrimitiveBuilder
      property colliders = [] of PhysicsCollider

      def initialize(@name : String)
      end

      def add_material(mat : PbrMaterial) : Int32
        idx = @materials.size
        @materials << mat
        @primitives << PrimitiveBuilder.new(idx)
        idx
      end

      def primitive(mat_idx : Int32) : PrimitiveBuilder
        @primitives[mat_idx]
      end

      def total_triangles : Int32
        @primitives.sum(&.triangle_count)
      end

      def total_vertices : Int32
        @primitives.sum(&.vertex_count)
      end

      def active_material_count : Int32
        @primitives.count { |prim| !prim.empty? }
      end

      def compute_bounds : {Vec3, Vec3}?
        min_x = Float64::MAX
        min_y = Float64::MAX
        min_z = Float64::MAX
        max_x = -Float64::MAX
        max_y = -Float64::MAX
        max_z = -Float64::MAX
        any_vertex = false

        @primitives.each do |prim|
          pos = prim.positions
          pos_idx = 0
          while pos_idx + 2 < pos.size
            vx = pos[pos_idx].to_f64
            vy = pos[pos_idx + 1].to_f64
            vz = pos[pos_idx + 2].to_f64
            min_x = vx if vx < min_x
            min_y = vy if vy < min_y
            min_z = vz if vz < min_z
            max_x = vx if vx > max_x
            max_y = vy if vy > max_y
            max_z = vz if vz > max_z
            any_vertex = true
            pos_idx += 3
          end
        end

        return unless any_vertex
        {Vec3.new(min_x, min_y, min_z), Vec3.new(max_x, max_y, max_z)}
      end

      def compute_bounding_sphere_radius(center : Vec3) : Float64
        max_r2 = 0.0
        @primitives.each do |prim|
          pos = prim.positions
          pos_idx = 0
          while pos_idx + 2 < pos.size
            dx = pos[pos_idx].to_f64 - center.x
            dy = pos[pos_idx + 1].to_f64 - center.y
            dz = pos[pos_idx + 2].to_f64 - center.z
            d2 = dx * dx + dy * dy + dz * dz
            max_r2 = d2 if d2 > max_r2
            pos_idx += 3
          end
        end
        Math.max(Math.sqrt(max_r2), 1e-4)
      end
    end
  end
end
