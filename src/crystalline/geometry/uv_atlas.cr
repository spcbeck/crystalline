module Crystalline
  module Geometry
    # Packs non-overlapping, seam-split `[0, 1]` UV2 bake coordinates (`TEXCOORD_1`)
    # across every triangle in a `MeshDocument` using planar-chart BFS and deterministic shelf packing.
    module UvAtlas
      extend self

      private struct TriData
        getter idx0 : Int32
        getter idx1 : Int32
        getter idx2 : Int32
        getter normal : Vec3
        getter axis : Int32
        getter plane_d : Float64

        def initialize(
          @idx0 : Int32,
          @idx1 : Int32,
          @idx2 : Int32,
          @normal : Vec3,
          @axis : Int32,
          @plane_d : Float64,
        )
        end
      end

      private class Chart
        getter prim_idx : Int32
        getter axis : Int32
        getter tris : Array(Int32)
        getter local_u = [] of Float64
        getter local_v = [] of Float64
        getter vert_map = {} of Int32 => Int32
        getter orig_verts = [] of Int32
        property width : Float64 = 1e-4
        property height : Float64 = 1e-4
        property packed_x : Float64 = 0.0
        property packed_y : Float64 = 0.0

        def initialize(@prim_idx : Int32, @axis : Int32, @tris : Array(Int32))
        end
      end

      # Generates non-overlapping normalized `[0, 1]` UV2 coordinates across all primitives of `doc`.
      def pack_uv2!(doc : MeshDocument, margin : Float64 = 0.004) : Nil
        charts = [] of Chart
        prim_tris = Array(Array(TriData)).new(doc.primitives.size) { [] of TriData }

        doc.primitives.each_with_index do |prim, p_idx|
          next if prim.empty?
          tris = extract_primitive_tris(prim)
          prim_tris[p_idx] = tris
          extract_charts(prim, p_idx, tris, charts)
        end

        return if charts.empty?

        # Pack globally so no two triangles share UV2 space across primitives or materials.
        side = pack_charts!(charts, margin.clamp(0.0005, 0.05))
        inv_side = side > 1e-9 ? 1.0 / side : 1.0

        prim_charts = Array(Array(Chart)).new(doc.primitives.size) { [] of Chart }
        charts.each { |chart| prim_charts[chart.prim_idx] << chart }

        doc.primitives.each_with_index do |prim, p_idx|
          next if prim.empty?
          rebuild_primitive_with_uv2!(prim, prim_tris[p_idx], prim_charts[p_idx], inv_side)
        end
      end

      private def extract_primitive_tris(prim : PrimitiveBuilder) : Array(TriData)
        n_tris = prim.triangle_count
        pos = prim.positions
        indices = prim.indices
        tris = Array(TriData).new(n_tris)

        n_tris.times do |tri_idx|
          i0 = indices[tri_idx * 3].to_i32
          i1 = indices[tri_idx * 3 + 1].to_i32
          i2 = indices[tri_idx * 3 + 2].to_i32

          a = Vec3.new(pos[i0 * 3].to_f64, pos[i0 * 3 + 1].to_f64, pos[i0 * 3 + 2].to_f64)
          b = Vec3.new(pos[i1 * 3].to_f64, pos[i1 * 3 + 1].to_f64, pos[i1 * 3 + 2].to_f64)
          c = Vec3.new(pos[i2 * 3].to_f64, pos[i2 * 3 + 1].to_f64, pos[i2 * 3 + 2].to_f64)

          cross = (b - a).cross(c - a)
          nrm = cross.length > 1e-12 ? cross.normalized : Vec3.new(0.0, 1.0, 0.0)
          axis = dominant_axis(nrm)
          plane_d = nrm.dot(a)
          tris << TriData.new(i0, i1, i2, nrm, axis, plane_d)
        end

        tris
      end

      private def extract_charts(
        prim : PrimitiveBuilder,
        prim_idx : Int32,
        tris : Array(TriData),
        out_charts : Array(Chart),
      ) : Nil
        n = tris.size
        return if n == 0

        edge_map = Hash({Int32, Int32}, Array(Int32)).new
        tris.each_with_index do |tri, tri_idx|
          record_edge(edge_map, tri.idx0, tri.idx1, tri_idx)
          record_edge(edge_map, tri.idx1, tri.idx2, tri_idx)
          record_edge(edge_map, tri.idx2, tri.idx0, tri_idx)
        end

        visited = Array(Bool).new(n, false)
        pos = prim.positions

        n.times do |seed_ti|
          next if visited[seed_ti]
          visited[seed_ti] = true
          seed_tri = tris[seed_ti]
          seed_nrm = seed_tri.normal
          axis = seed_tri.axis

          group = [seed_ti]
          queue = [seed_ti]
          q_head = 0

          while q_head < queue.size
            cur_ti = queue[q_head]
            q_head += 1
            cur = tris[cur_ti]

            {
              {cur.idx0, cur.idx1},
              {cur.idx1, cur.idx2},
              {cur.idx2, cur.idx0},
            }.each do |(edge_a, edge_b)|
              key = edge_a < edge_b ? {edge_a, edge_b} : {edge_b, edge_a}
              neighbors = edge_map[key]?
              next unless neighbors

              neighbors.each do |nb_ti|
                next if visited[nb_ti]
                nb = tris[nb_ti]
                next unless nb.axis == axis
                next unless nb.normal.dot(cur.normal) > 0.995
                next unless nb.normal.dot(seed_nrm) > 0.75
                next unless (nb.plane_d - cur.plane_d).abs < 1e-4

                visited[nb_ti] = true
                queue << nb_ti
                group << nb_ti
              end
            end
          end

          chart = Chart.new(prim_idx, axis, group)
          project_chart!(chart, pos, tris)
          out_charts << chart
        end
      end

      private def record_edge(
        edge_map : Hash({Int32, Int32}, Array(Int32)),
        a : Int32,
        b : Int32,
        tri_idx : Int32,
      ) : Nil
        key = a < b ? {a, b} : {b, a}
        list = edge_map[key]?
        if list
          list << tri_idx
        else
          edge_map[key] = [tri_idx]
        end
      end

      private def dominant_axis(nrm : Vec3) : Int32
        ax = nrm.x.abs
        ay = nrm.y.abs
        az = nrm.z.abs
        if ax >= ay && ax >= az
          nrm.x >= 0.0 ? 0 : 1
        elsif ay >= ax && ay >= az
          nrm.y >= 0.0 ? 2 : 3
        else
          nrm.z >= 0.0 ? 4 : 5
        end
      end

      private def project_point(pos : Array(Float32), v_idx : Int32, axis : Int32) : {Float64, Float64}
        x = pos[v_idx * 3].to_f64
        y = pos[v_idx * 3 + 1].to_f64
        z = pos[v_idx * 3 + 2].to_f64
        case axis
        when 0 then {z, y}  # +X
        when 1 then {-z, y} # -X
        when 2 then {x, z}  # +Y
        when 3 then {x, -z} # -Y
        when 4 then {x, y}  # +Z
        else        {-x, y} # -Z
        end
      end

      private def project_chart!(chart : Chart, pos : Array(Float32), tris : Array(TriData)) : Nil
        min_u = Float64::MAX
        max_u = -Float64::MAX
        min_v = Float64::MAX
        max_v = -Float64::MAX

        chart.tris.each do |tri_idx|
          tri = tris[tri_idx]
          {tri.idx0, tri.idx1, tri.idx2}.each do |v_idx|
            next if chart.vert_map.has_key?(v_idx)
            pu, pv = project_point(pos, v_idx, chart.axis)
            local_idx = chart.orig_verts.size
            chart.vert_map[v_idx] = local_idx
            chart.orig_verts << v_idx
            chart.local_u << pu
            chart.local_v << pv

            min_u = pu if pu < min_u
            max_u = pu if pu > max_u
            min_v = pv if pv < min_v
            max_v = pv if pv > max_v
          end
        end

        chart.local_u.size.times do |i|
          chart.local_u[i] -= min_u
          chart.local_v[i] -= min_v
        end

        chart.width = Math.max(max_u - min_u, 1e-4)
        chart.height = Math.max(max_v - min_v, 1e-4)
      end

      private def pack_charts!(charts : Array(Chart), margin : Float64) : Float64
        sorted = charts.map_with_index { |chart, idx| {chart, idx} }
        sorted.sort! do |lhs, rhs|
          c1, i1 = lhs
          c2, i2 = rhs
          cmp = c2.height <=> c1.height
          cmp = c2.width <=> c1.width if cmp == 0
          cmp = i1 <=> i2 if cmp == 0
          cmp
        end

        total_area = charts.sum { |chart| chart.width * chart.height }
        max_dim = charts.max_of { |chart| Math.max(chart.width, chart.height) }
        side = Math.max(max_dim * 1.10, Math.sqrt(total_area) * 1.20)
        side = 1e-3 if side < 1e-3

        64.times do
          pad = side * margin
          if try_pack_shelf?(sorted, side, pad)
            return side
          end
          side *= 1.15
        end

        # Unreachable under geometric growth, but keeps fallback safe.
        try_pack_shelf?(sorted, side, side * margin)
        side
      end

      private def try_pack_shelf?(
        sorted : Array({Chart, Int32}),
        side : Float64,
        pad : Float64,
      ) : Bool
        limit = side - pad
        cur_x = pad
        cur_y = pad
        row_h = 0.0

        sorted.each do |(chart, _idx)|
          if chart.width > side - pad * 2.0 || chart.height > side - pad * 2.0
            return false
          end

          if cur_x + chart.width > limit && cur_x > pad
            cur_x = pad
            cur_y += row_h + pad
            row_h = 0.0
          end

          return false if cur_y + chart.height > limit

          chart.packed_x = cur_x
          chart.packed_y = cur_y
          cur_x += chart.width + pad
          row_h = chart.height if chart.height > row_h
        end

        true
      end

      private def rebuild_primitive_with_uv2!(
        prim : PrimitiveBuilder,
        tris : Array(TriData),
        charts : Array(Chart),
        inv_side : Float64,
      ) : Nil
        src_pos = prim.positions
        src_nrm = prim.normals
        src_uv = prim.uvs

        total_verts = charts.sum(&.orig_verts.size)
        new_pos = Array(Float32).new(total_verts * 3)
        new_nrm = Array(Float32).new(total_verts * 3)
        new_uv = Array(Float32).new(total_verts * 2)
        new_uv2 = Array(Float32).new(total_verts * 2)
        new_indices = Array(UInt32).new(tris.size * 3)

        v_offset = 0_u32
        charts.each do |chart|
          chart.orig_verts.each_with_index do |orig_v, local_idx|
            new_pos << src_pos[orig_v * 3] << src_pos[orig_v * 3 + 1] << src_pos[orig_v * 3 + 2]
            new_nrm << src_nrm[orig_v * 3] << src_nrm[orig_v * 3 + 1] << src_nrm[orig_v * 3 + 2]
            new_uv << src_uv[orig_v * 2] << src_uv[orig_v * 2 + 1]

            u2 = ((chart.packed_x + chart.local_u[local_idx]) * inv_side).clamp(0.0, 1.0)
            v2 = ((chart.packed_y + chart.local_v[local_idx]) * inv_side).clamp(0.0, 1.0)
            new_uv2 << u2.to_f32 << v2.to_f32
          end

          chart.tris.each do |tri_idx|
            tri = tris[tri_idx]
            new_indices << (v_offset + chart.vert_map[tri.idx0].to_u32)
            new_indices << (v_offset + chart.vert_map[tri.idx1].to_u32)
            new_indices << (v_offset + chart.vert_map[tri.idx2].to_u32)
          end

          v_offset += chart.orig_verts.size.to_u32
        end

        prim.replace_geometry!(new_pos, new_nrm, new_uv, new_uv2, new_indices)
      end
    end
  end
end
