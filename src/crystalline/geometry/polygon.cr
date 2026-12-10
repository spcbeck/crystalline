module Crystalline
  module Geometry
    # Planar XZ polygon winding, normalization, and ear-clipping triangulation helpers.
    module Polygon
      extend self

      # Computes signed 2D shoelace area in the XZ plane (`0.5 * sum(x_i * z_{i+1} - x_{i+1} * z_i)`).
      def signed_area(pts : Array(Vec2)) : Float64
        return 0.0 if pts.size < 3
        sum = 0.0
        n = pts.size
        n.times do |i|
          a = pts[i]
          b = pts[(i + 1) % n]
          sum += a.x * b.z - b.x * a.z
        end
        sum * 0.5
      end

      # Removes near-duplicate consecutive vertices and strips a redundant closing point.
      def clean(pts : Array(Vec2), eps : Float64 = 1e-6) : Array(Vec2)
        cleaned = [] of Vec2
        pts.each do |point|
          next if !cleaned.empty? && (point - cleaned.last).length < eps
          cleaned << point
        end
        if cleaned.size > 1 && (cleaned.last - cleaned.first).length < eps
          cleaned.pop
        end
        cleaned
      end

      # Ensures right-handed Y-up winding so top caps face `+Y` (`cross2 < 0`) and perimeter edges face outward.
      def orient_top_up(pts : Array(Vec2)) : Array(Vec2)
        cleaned = clean(pts)
        raise GeneratorError.new("Polygon footprint requires at least 3 distinct vertices") if cleaned.size < 3
        area = signed_area(cleaned)
        raise GeneratorError.new("Polygon footprint is degenerate (zero area)") if area.abs < 1e-9
        area > 0.0 ? cleaned.reverse : cleaned
      end

      # Alias ensuring consistent XZ boundary orientation (`signed_area > 0`).
      def ensure_ccw(pts : Array(Vec2)) : Array(Vec2)
        cleaned = clean(pts)
        raise GeneratorError.new("Polygon footprint requires at least 3 distinct vertices") if cleaned.size < 3
        area = signed_area(cleaned)
        raise GeneratorError.new("Polygon footprint is degenerate (zero area)") if area.abs < 1e-9
        area < 0.0 ? cleaned.reverse : cleaned
      end

      # Triangulates a simple polygon into vertex index triples oriented for `+Y` upward normals.
      def triangulate(pts : Array(Vec2)) : Array({Int32, Int32, Int32})
        oriented = orient_top_up(pts)
        rem = (0...oriented.size).to_a
        tris = [] of {Int32, Int32, Int32}

        guard = 0
        max_iters = oriented.size * oriented.size + 16
        while rem.size > 3 && guard < max_iters
          guard += 1
          ear_pos : Int32? = nil
          n = rem.size

          n.times do |i|
            i_prev = rem[(i - 1) % n]
            i_curr = rem[i]
            i_next = rem[(i + 1) % n]

            a = oriented[i_prev]
            b = oriented[i_curr]
            c = oriented[i_next]

            # Convex ear for top-up winding has cross2(a, b, c) < 0.
            next unless cross2(a, b, c) < -1e-9

            contains_other = rem.any? do |idx|
              idx != i_prev && idx != i_curr && idx != i_next && point_in_triangle?(oriented[idx], a, b, c)
            end
            next if contains_other

            ear_pos = i
            tris << {i_prev, i_curr, i_next}
            break
          end

          if pos = ear_pos
            rem.delete_at(pos)
          else
            # Collinear/sliver fallback: prune the smallest-area convex or collinear corner safely.
            dropped = false
            n.times do |i|
              i_prev = rem[(i - 1) % n]
              i_curr = rem[i]
              i_next = rem[(i + 1) % n]
              c2 = cross2(oriented[i_prev], oriented[i_curr], oriented[i_next])
              if c2.abs <= 1e-7
                rem.delete_at(i)
                dropped = true
                break
              end
            end
            break unless dropped
          end
        end

        if rem.size == 3
          i0, i1, i2 = rem[0], rem[1], rem[2]
          if cross2(oriented[i0], oriented[i1], oriented[i2]) < -1e-9
            tris << {i0, i1, i2}
          elsif cross2(oriented[i0], oriented[i1], oriented[i2]) > 1e-9
            tris << {i0, i2, i1}
          end
        end

        tris
      end

      private def cross2(a : Vec2, b : Vec2, c : Vec2) : Float64
        (b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x)
      end

      private def point_in_triangle?(p : Vec2, a : Vec2, b : Vec2, c : Vec2) : Bool
        # Oriented for top-up winding where triangle interior satisfies c0 <= 0, c1 <= 0, c2 <= 0.
        c0 = cross2(a, b, p)
        c1 = cross2(b, c, p)
        c2 = cross2(c, a, p)
        eps = 1e-9
        c0 <= eps && c1 <= eps && c2 <= eps
      end
    end
  end
end
