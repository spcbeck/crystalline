require "file_utils"
require "json"
require "random/secure"

module Crystalline
  # Writes `Geometry::MeshDocument` instances into self-contained binary glTF 2.0 (`.glb`) files.
  module GlbWriter
    extend self

    GLB_MAGIC      = 0x46546C67_u32
    GLB_VERSION    =          2_u32
    CHUNK_JSON     = 0x4E4F534A_u32
    CHUNK_BIN      = 0x004E4942_u32
    TYPE_FLOAT     =           5126
    TYPE_UINT32    =           5125
    TARGET_ARRAY   =          34962
    TARGET_ELEMENT =          34963

    def write(doc : Geometry::MeshDocument, out_path : String) : Nil
      active_prims = doc.primitives.reject(&.empty?)
      raise ExportError.new("Cannot export empty MeshDocument '#{doc.name}'") if active_prims.empty?

      bin_io = IO::Memory.new
      buffer_views = [] of JSON::Any
      accessors = [] of JSON::Any
      gl_materials = [] of JSON::Any
      gl_primitives = [] of JSON::Any
      mat_remap = {} of Int32 => Int32

      active_prims.each do |prim|
        unless mat_remap.has_key?(prim.material_index)
          mat = doc.materials[prim.material_index]
          new_mat_idx = gl_materials.size
          mat_remap[prim.material_index] = new_mat_idx
          gl_materials << build_material_json(mat)
        end

        pos_bv, pos_acc = append_vec_accessor(
          bin_io, buffer_views, accessors, prim.positions, "VEC3", 3,
          compute_minmax: true
        )
        _ = pos_bv
        _, nrm_acc = append_vec_accessor(bin_io, buffer_views, accessors, prim.normals, "VEC3", 3)
        _, uv_acc = append_vec_accessor(bin_io, buffer_views, accessors, prim.uvs, "VEC2", 2)
        uv2_acc = prim.has_uv2? ? append_vec_accessor(bin_io, buffer_views, accessors, prim.uv2s, "VEC2", 2)[1] : nil
        _, idx_acc = append_index_accessor(bin_io, buffer_views, accessors, prim.indices)

        attrs = {
          "POSITION"   => pos_acc,
          "NORMAL"     => nrm_acc,
          "TEXCOORD_0" => uv_acc,
        }
        attrs["TEXCOORD_1"] = uv2_acc if uv2_acc

        gl_primitives << JSON.parse({
          "attributes" => attrs,
          "indices"    => idx_acc,
          "material"   => mat_remap[prim.material_index],
          "mode"       => 4,
        }.to_json)
      end

      while (bin_io.size % 4) != 0
        bin_io.write_byte(0_u8)
      end
      bin_bytes = bin_io.to_slice

      gltf = if doc.colliders.empty?
               {
                 "asset" => {
                   "version"   => "2.0",
                   "generator" => "crystalline #{Crystalline::VERSION}",
                 },
                 "scene"       => 0,
                 "scenes"      => [{"nodes" => [0]}],
                 "nodes"       => [{"mesh" => 0, "name" => doc.name}],
                 "meshes"      => [{"name" => doc.name, "primitives" => gl_primitives}],
                 "materials"   => gl_materials,
                 "buffers"     => [{"byteLength" => bin_bytes.size}],
                 "bufferViews" => buffer_views,
                 "accessors"   => accessors,
               }.to_json
             else
               build_gltf_with_physics_json(doc, gl_primitives, gl_materials, bin_bytes.size, buffer_views, accessors)
             end

      json_io = IO::Memory.new
      json_io.print(gltf)
      while (json_io.size % 4) != 0
        json_io.write_byte(0x20_u8)
      end
      json_bytes = json_io.to_slice

      out_dir = File.dirname(out_path)
      begin
        FileUtils.mkdir_p(out_dir) unless Dir.exists?(out_dir)
      rescue File::AlreadyExistsError
        raise ExportError.new("Output parent is not a directory: #{out_dir}") unless Dir.exists?(out_dir)
      end

      total_len = (12 + 8 + json_bytes.size + 8 + bin_bytes.size).to_u32
      tmp_path = "#{out_path}.tmp.#{Random::Secure.hex(6)}"

      begin
        File.open(tmp_path, "wb") do |file|
          file.write_bytes(GLB_MAGIC, IO::ByteFormat::LittleEndian)
          file.write_bytes(GLB_VERSION, IO::ByteFormat::LittleEndian)
          file.write_bytes(total_len, IO::ByteFormat::LittleEndian)

          file.write_bytes(json_bytes.size.to_u32, IO::ByteFormat::LittleEndian)
          file.write_bytes(CHUNK_JSON, IO::ByteFormat::LittleEndian)
          file.write(json_bytes)

          file.write_bytes(bin_bytes.size.to_u32, IO::ByteFormat::LittleEndian)
          file.write_bytes(CHUNK_BIN, IO::ByteFormat::LittleEndian)
          file.write(bin_bytes)
        end
        File.rename(tmp_path, out_path)
      rescue ex
        File.delete?(tmp_path)
        raise ex
      end
    end

    private def build_material_json(mat : Geometry::PbrMaterial) : JSON::Any
      bc = mat.base_color
      obj = {
        "name"                 => mat.name,
        "pbrMetallicRoughness" => {
          "baseColorFactor" => [
            bc[0].clamp(0.0, 1.0),
            bc[1].clamp(0.0, 1.0),
            bc[2].clamp(0.0, 1.0),
            bc[3].clamp(0.0, 1.0),
          ],
          "metallicFactor"  => mat.metallic.clamp(0.0, 1.0),
          "roughnessFactor" => mat.roughness.clamp(0.0, 1.0),
        },
        "doubleSided" => mat.double_sided?,
      }
      parsed = JSON.parse(obj.to_json)
      if em = mat.emissive
        parsed.as_h["emissiveFactor"] = JSON.parse([
          em[0].clamp(0.0, 1.0),
          em[1].clamp(0.0, 1.0),
          em[2].clamp(0.0, 1.0),
        ].to_json)
      end
      parsed
    end

    private def append_vec_accessor(
      bin_io : IO::Memory,
      buffer_views : Array(JSON::Any),
      accessors : Array(JSON::Any),
      data : Array(Float32),
      vec_type : String,
      comps : Int32,
      compute_minmax : Bool = false,
    ) : {Int32, Int32}
      while (bin_io.size % 4) != 0
        bin_io.write_byte(0_u8)
      end
      offset = bin_io.size
      min_v = [Float64::MAX, Float64::MAX, Float64::MAX]
      max_v = [-Float64::MAX, -Float64::MAX, -Float64::MAX]

      data.each_with_index do |val, idx|
        bin_io.write_bytes(val, IO::ByteFormat::LittleEndian)
        if compute_minmax
          c = idx % comps
          fv = val.to_f64
          min_v[c] = fv if fv < min_v[c]
          max_v[c] = fv if fv > max_v[c]
        end
      end

      byte_len = bin_io.size - offset
      bv_idx = buffer_views.size
      buffer_views << JSON.parse({
        "buffer"     => 0,
        "byteOffset" => offset,
        "byteLength" => byte_len,
        "target"     => TARGET_ARRAY,
      }.to_json)

      acc_idx = accessors.size
      acc = {
        "bufferView"    => bv_idx,
        "componentType" => TYPE_FLOAT,
        "count"         => data.size // comps,
        "type"          => vec_type,
      }
      acc_json = JSON.parse(acc.to_json)
      if compute_minmax && comps == 3 && !data.empty?
        acc_json.as_h["min"] = JSON.parse([min_v[0], min_v[1], min_v[2]].to_json)
        acc_json.as_h["max"] = JSON.parse([max_v[0], max_v[1], max_v[2]].to_json)
      end
      accessors << acc_json
      {bv_idx, acc_idx}
    end

    private def append_index_accessor(
      bin_io : IO::Memory,
      buffer_views : Array(JSON::Any),
      accessors : Array(JSON::Any),
      indices : Array(UInt32),
    ) : {Int32, Int32}
      while (bin_io.size % 4) != 0
        bin_io.write_byte(0_u8)
      end
      offset = bin_io.size
      indices.each { |idx| bin_io.write_bytes(idx, IO::ByteFormat::LittleEndian) }
      byte_len = bin_io.size - offset

      bv_idx = buffer_views.size
      buffer_views << JSON.parse({
        "buffer"     => 0,
        "byteOffset" => offset,
        "byteLength" => byte_len,
        "target"     => TARGET_ELEMENT,
      }.to_json)

      acc_idx = accessors.size
      accessors << JSON.parse({
        "bufferView"    => bv_idx,
        "componentType" => TYPE_UINT32,
        "count"         => indices.size,
        "type"          => "SCALAR",
      }.to_json)
      {bv_idx, acc_idx}
    end

    private def build_gltf_with_physics_json(
      doc : Geometry::MeshDocument,
      gl_primitives : Array(JSON::Any),
      gl_materials : Array(JSON::Any),
      bin_size : Int32,
      buffer_views : Array(JSON::Any),
      accessors : Array(JSON::Any),
    ) : String
      child_indices = (1..doc.colliders.size).map { |idx| JSON::Any.new(idx.to_i64) }
      nodes = [
        JSON::Any.new({
          "mesh"     => JSON::Any.new(0_i64),
          "name"     => JSON::Any.new(doc.name),
          "children" => JSON::Any.new(child_indices),
        }),
      ]
      shapes = [] of JSON::Any

      doc.colliders.each_with_index do |collider, idx|
        shape_idx = shapes.size
        shape_entry = case collider.shape_type
                      when "sphere"
                        {
                          "type"   => JSON::Any.new("sphere"),
                          "sphere" => JSON::Any.new({"radius" => JSON::Any.new(collider.radius)}),
                        }
                      when "capsule"
                        {
                          "type"    => JSON::Any.new("capsule"),
                          "capsule" => JSON::Any.new({
                            "height"       => JSON::Any.new(collider.height),
                            "radiusTop"    => JSON::Any.new(collider.radius),
                            "radiusBottom" => JSON::Any.new(collider.radius),
                          }),
                        }
                      else
                        sz = collider.size
                        {
                          "type" => JSON::Any.new("box"),
                          "box"  => JSON::Any.new({
                            "size" => JSON::Any.new([JSON::Any.new(sz.x), JSON::Any.new(sz.y), JSON::Any.new(sz.z)]),
                          }),
                        }
                      end
        shapes << JSON::Any.new(shape_entry)

        rb_ext = {
          "collider" => JSON::Any.new({
            "geometry" => JSON::Any.new({"shape" => JSON::Any.new(shape_idx.to_i64)}),
          }),
        }
        if mass = collider.mass
          rb_ext["motion"] = JSON::Any.new({"mass" => JSON::Any.new(mass)})
        end

        center = collider.center
        nodes << JSON::Any.new({
          "name"        => JSON::Any.new("#{doc.name}_Collider_#{idx}"),
          "translation" => JSON::Any.new([JSON::Any.new(center.x), JSON::Any.new(center.y), JSON::Any.new(center.z)]),
          "extensions"  => JSON::Any.new({"KHR_physics_rigid_bodies" => JSON::Any.new(rb_ext)}),
        })
      end

      {
        "asset" => {
          "version"   => "2.0",
          "generator" => "crystalline #{Crystalline::VERSION}",
        },
        "extensionsUsed" => ["KHR_implicit_shapes", "KHR_physics_rigid_bodies"],
        "extensions"     => {
          "KHR_implicit_shapes" => {
            "shapes" => shapes,
          },
        },
        "scene"       => 0,
        "scenes"      => [{"nodes" => [0]}],
        "nodes"       => nodes,
        "meshes"      => [{"name" => doc.name, "primitives" => gl_primitives}],
        "materials"   => gl_materials,
        "buffers"     => [{"byteLength" => bin_size}],
        "bufferViews" => buffer_views,
        "accessors"   => accessors,
      }.to_json
    end
  end
end
