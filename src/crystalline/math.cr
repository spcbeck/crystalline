module Crystalline
  # Immutable 2D vector in the horizontal XZ plane.
  struct Vec2
    getter x : Float64
    getter z : Float64

    def initialize(@x : Float64, @z : Float64)
    end

    def +(other : Vec2) : Vec2
      Vec2.new(@x + other.x, @z + other.z)
    end

    def -(other : Vec2) : Vec2
      Vec2.new(@x - other.x, @z - other.z)
    end

    def *(other : Float64) : Vec2
      Vec2.new(@x * other, @z * other)
    end

    def length : Float64
      Math.hypot(@x, @z)
    end
  end

  # Immutable 3D vector using Y-up right-handed coordinates.
  struct Vec3
    getter x : Float64
    getter y : Float64
    getter z : Float64

    def initialize(@x : Float64, @y : Float64, @z : Float64)
    end

    def +(other : Vec3) : Vec3
      Vec3.new(@x + other.x, @y + other.y, @z + other.z)
    end

    def -(other : Vec3) : Vec3
      Vec3.new(@x - other.x, @y - other.y, @z - other.z)
    end

    def *(other : Float64) : Vec3
      Vec3.new(@x * other, @y * other, @z * other)
    end

    def dot(other : Vec3) : Float64
      @x * other.x + @y * other.y + @z * other.z
    end

    def cross(other : Vec3) : Vec3
      Vec3.new(
        @y * other.z - @z * other.y,
        @z * other.x - @x * other.z,
        @x * other.y - @y * other.x
      )
    end

    def length : Float64
      Math.sqrt(@x * @x + @y * @y + @z * @z)
    end

    def normalized : Vec3
      len = length
      return Vec3.new(0.0, 1.0, 0.0) if len < 1e-8
      inv = 1.0 / len
      Vec3.new(@x * inv, @y * inv, @z * inv)
    end
  end

  # Deterministic SplitMix64 pseudo-random number generator for repeatable mesh synthesis.
  struct Rng
    @state : UInt64

    def initialize(seed : UInt64)
      @state = seed == 0_u64 ? 0x9e3779b97f4a7c15_u64 : seed
    end

    def next_u64 : UInt64
      @state &+= 0x9e3779b97f4a7c15_u64
      z = @state
      z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9_u64
      z = (z ^ (z >> 27)) &* 0x94d049bb133111eb_u64
      z ^ (z >> 31)
    end

    # Returns a uniform Float64 in [0.0, 1.0).
    def next_f64 : Float64
      ((next_u64 >> 11).to_f64) / (1_u64 << 53).to_f64
    end

    def range(min : Float64, max : Float64) : Float64
      min + (max - min) * next_f64
    end

    def chance?(probability : Float64) : Bool
      next_f64 < probability
    end

    # Non-mutating stateless 64-bit hash helper for indexed loops.
    def self.mix(val : Int64 | UInt64) : UInt64
      z = val.to_u64! &+ 0x9e3779b97f4a7c15_u64
      z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9_u64
      z = (z ^ (z >> 27)) &* 0x94d049bb133111eb_u64
      z ^ (z >> 31)
    end
  end

  # Shared spline and color-space helpers for procedural geometry synthesis.
  module MathUtil
    extend self

    # Evaluates a cubic Catmull-Rom spline at normalized parameter t in [0, 1].
    def catmull_rom(p0 : Vec3, p1 : Vec3, p2 : Vec3, p3 : Vec3, t : Float64) : Vec3
      t2 = t * t
      t3 = t2 * t
      Vec3.new(
        0.5 * ((2.0 * p1.x) + (-p0.x + p2.x) * t + (2.0 * p0.x - 5.0 * p1.x + 4.0 * p2.x - p3.x) * t2 + (-p0.x + 3.0 * p1.x - 3.0 * p2.x + p3.x) * t3),
        0.5 * ((2.0 * p1.y) + (-p0.y + p2.y) * t + (2.0 * p0.y - 5.0 * p1.y + 4.0 * p2.y - p3.y) * t2 + (-p0.y + 3.0 * p1.y - 3.0 * p2.y + p3.y) * t3),
        0.5 * ((2.0 * p1.z) + (-p0.z + p2.z) * t + (2.0 * p0.z - 5.0 * p1.z + 4.0 * p2.z - p3.z) * t2 + (-p0.z + 3.0 * p1.z - 3.0 * p2.z + p3.z) * t3)
      )
    end

    # Converts sRGB channel values in [0, 1] into linear RGBA components for glTF 2.0 materials.
    def srgb_to_linear(r : Float64, g : Float64, b : Float64, a : Float64 = 1.0) : {Float64, Float64, Float64, Float64}
      {channel_linear(r), channel_linear(g), channel_linear(b), a}
    end

    private def channel_linear(c : Float64) : Float64
      c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4
    end
  end
end
