module FlatBuffers
  # Zero-copy FlatBuffers table reader operating over an immutable `Bytes` slice.
  struct Table
    getter bytes : Bytes
    getter pos : Int32

    def self.root(bytes : Bytes) : Table
      raise Error.new("FlatBuffers buffer too small (#{bytes.size} bytes)") if bytes.size < 4
      root_pos_i64 = IO::ByteFormat::LittleEndian.decode(UInt32, bytes[0, 4]).to_i64
      if root_pos_i64 < 4_i64 || root_pos_i64 + 4_i64 > bytes.size.to_i64
        raise Error.new("FlatBuffers root offset #{root_pos_i64} out of bounds for size #{bytes.size}")
      end
      new(bytes, root_pos_i64.to_i32)
    end

    def initialize(@bytes : Bytes, @pos : Int32)
      if @pos < 0 || @pos + 4 > @bytes.size
        raise Error.new("FlatBuffers table position #{@pos} out of bounds for size #{@bytes.size}")
      end
    end

    @[AlwaysInline]
    def vtable_pos : Int32
      vt_pos = @pos.to_i64 - read_i32(@pos).to_i64
      if vt_pos < 0_i64 || vt_pos + 4_i64 > @bytes.size.to_i64
        raise Error.new("FlatBuffers vtable position #{vt_pos} out of bounds")
      end
      vt_pos.to_i32
    end

    # Returns the absolute byte offset of field `slot` (0-based), or `0` if absent.
    @[AlwaysInline]
    def field_pos(slot : Int32) : Int32
      voffset(4 + slot * 2)
    end

    # Returns the absolute byte offset of the field at vtable byte offset `vt_byte_off`, or `0` if absent.
    @[AlwaysInline]
    def voffset(vt_byte_off : Int32) : Int32
      vt_pos = vtable_pos
      vt_len = read_u16(vt_pos).to_i32
      if vt_len < 4 || vt_pos.to_i64 + vt_len.to_i64 > @bytes.size.to_i64
        raise Error.new("FlatBuffers vtable length #{vt_len} out of bounds")
      end
      return 0 if vt_byte_off + 2 > vt_len
      rel = read_u16(vt_pos + vt_byte_off).to_i32
      return 0 if rel == 0
      abs = @pos.to_i64 + rel.to_i64
      if abs < 0_i64 || abs >= @bytes.size.to_i64
        raise Error.new("FlatBuffers field offset #{abs} out of bounds")
      end
      abs.to_i32
    end

    def get_bool(slot : Int32, default : Bool = false) : Bool
      fpos = field_pos(slot)
      fpos == 0 ? default : read_u8(fpos) != 0_u8
    end

    def get_u8(slot : Int32, default : UInt8 = 0_u8) : UInt8
      fpos = field_pos(slot)
      fpos == 0 ? default : read_u8(fpos)
    end

    def get_i8(slot : Int32, default : Int8 = 0_i8) : Int8
      fpos = field_pos(slot)
      fpos == 0 ? default : read_u8(fpos).to_i8!
    end

    def get_u16(slot : Int32, default : UInt16 = 0_u16) : UInt16
      fpos = field_pos(slot)
      fpos == 0 ? default : read_u16(fpos)
    end

    def get_i16(slot : Int32, default : Int16 = 0_i16) : Int16
      fpos = field_pos(slot)
      fpos == 0 ? default : read_i16(fpos)
    end

    def get_u32(slot : Int32, default : UInt32 = 0_u32) : UInt32
      fpos = field_pos(slot)
      fpos == 0 ? default : read_u32(fpos)
    end

    def get_i32(slot : Int32, default : Int32 = 0_i32) : Int32
      fpos = field_pos(slot)
      fpos == 0 ? default : read_i32(fpos)
    end

    def get_u64(slot : Int32, default : UInt64 = 0_u64) : UInt64
      fpos = field_pos(slot)
      fpos == 0 ? default : read_u64(fpos)
    end

    def get_i64(slot : Int32, default : Int64 = 0_i64) : Int64
      fpos = field_pos(slot)
      fpos == 0 ? default : read_i64(fpos)
    end

    def get_f32(slot : Int32, default : Float32 = 0.0_f32) : Float32
      fpos = field_pos(slot)
      fpos == 0 ? default : read_f32(fpos)
    end

    def get_f64(slot : Int32, default : Float64 = 0.0_f64) : Float64
      fpos = field_pos(slot)
      fpos == 0 ? default : read_f64(fpos)
    end

    def get_string(slot : Int32) : String?
      fpos = field_pos(slot)
      return nil if fpos == 0
      str_pos = fpos.to_i64 + read_u32(fpos).to_i64
      if str_pos < 0_i64 || str_pos + 4_i64 > @bytes.size.to_i64
        raise Error.new("FlatBuffers string offset #{str_pos} out of bounds")
      end
      len = read_u32(str_pos.to_i32).to_i64
      if len < 0_i64 || str_pos + 4_i64 + len > @bytes.size.to_i64
        raise Error.new("FlatBuffers string length #{len} out of bounds")
      end
      String.new(@bytes[str_pos.to_i32 + 4, len.to_i32])
    end

    def get_table(slot : Int32) : Table?
      fpos = field_pos(slot)
      return nil if fpos == 0
      sub_pos = fpos.to_i64 + read_u32(fpos).to_i64
      if sub_pos < 0_i64 || sub_pos + 4_i64 > @bytes.size.to_i64
        raise Error.new("FlatBuffers sub-table offset #{sub_pos} out of bounds")
      end
      Table.new(@bytes, sub_pos.to_i32)
    end

    # Returns the starting byte offset of an inline struct field, or `nil` if absent.
    def get_struct_pos(slot : Int32) : Int32?
      fpos = field_pos(slot)
      fpos == 0 ? nil : fpos
    end

    # Returns `{elements_start_pos, element_count}` for a vector field, or `nil` if absent.
    # Validates that `element_count * elem_size` fits inside `@bytes` to prevent OOM allocation bombs.
    def vector_info(slot : Int32, elem_size : Int32 = 1) : {Int32, Int32}?
      fpos = field_pos(slot)
      return nil if fpos == 0
      vec_pos = fpos.to_i64 + read_u32(fpos).to_i64
      if vec_pos < 0_i64 || vec_pos + 4_i64 > @bytes.size.to_i64
        raise Error.new("FlatBuffers vector offset #{vec_pos} out of bounds")
      end
      len = read_u32(vec_pos.to_i32).to_i64
      data_pos = vec_pos + 4_i64
      byte_span = len * elem_size.to_i64
      if len < 0_i64 || len > Int32::MAX.to_i64 || byte_span > (@bytes.size.to_i64 - data_pos)
        raise Error.new("FlatBuffers vector length #{len} (elem_size=#{elem_size}) exceeds buffer size #{@bytes.size}")
      end
      {data_pos.to_i32, len.to_i32}
    end

    def get_table_vector(slot : Int32) : Array(Table)
      info = vector_info(slot, elem_size: 4)
      return [] of Table unless info
      data_pos, len = info
      Array(Table).new(len) do |i|
        epos = data_pos + i * 4
        sub_pos = epos.to_i64 + read_u32(epos).to_i64
        if sub_pos < 0_i64 || sub_pos + 4_i64 > @bytes.size.to_i64
          raise Error.new("FlatBuffers table vector element offset #{sub_pos} out of bounds")
        end
        Table.new(@bytes, sub_pos.to_i32)
      end
    end

    def get_string_vector(slot : Int32) : Array(String)
      info = vector_info(slot, elem_size: 4)
      return [] of String unless info
      data_pos, len = info
      Array(String).new(len) do |i|
        epos = data_pos + i * 4
        str_pos = epos.to_i64 + read_u32(epos).to_i64
        if str_pos < 0_i64 || str_pos + 4_i64 > @bytes.size.to_i64
          raise Error.new("FlatBuffers string vector element offset #{str_pos} out of bounds")
        end
        slen = read_u32(str_pos.to_i32).to_i64
        if slen < 0_i64 || str_pos + 4_i64 + slen > @bytes.size.to_i64
          raise Error.new("FlatBuffers string vector element length #{slen} out of bounds")
        end
        String.new(@bytes[str_pos.to_i32 + 4, slen.to_i32])
      end
    end

    def get_i64_vector(slot : Int32) : Array(Int64)
      info = vector_info(slot, elem_size: 8)
      return [] of Int64 unless info
      data_pos, len = info
      Array(Int64).new(len) { |i| read_i64(data_pos + i * 8) }
    end

    def get_byte_vector(slot : Int32) : Bytes?
      info = vector_info(slot, elem_size: 1)
      return nil unless info
      data_pos, len = info
      @bytes[data_pos, len]
    end

    @[AlwaysInline]
    def read_u8(offset : Int32) : UInt8
      @bytes[offset]
    end

    @[AlwaysInline]
    def read_u16(offset : Int32) : UInt16
      {% unless flag?(:big_endian) %}
        raise IndexError.new if offset < 0 || offset + 2 > @bytes.size
        v = 0_u16
        Intrinsics.memcpy(pointerof(v).as(Void*), (@bytes.to_unsafe + offset).as(Void*), 2_u64, false)
        v
      {% else %}
        IO::ByteFormat::LittleEndian.decode(UInt16, @bytes[offset, 2])
      {% end %}
    end

    @[AlwaysInline]
    def read_i16(offset : Int32) : Int16
      {% unless flag?(:big_endian) %}
        raise IndexError.new if offset < 0 || offset + 2 > @bytes.size
        v = 0_i16
        Intrinsics.memcpy(pointerof(v).as(Void*), (@bytes.to_unsafe + offset).as(Void*), 2_u64, false)
        v
      {% else %}
        IO::ByteFormat::LittleEndian.decode(Int16, @bytes[offset, 2])
      {% end %}
    end

    @[AlwaysInline]
    def read_u32(offset : Int32) : UInt32
      {% unless flag?(:big_endian) %}
        raise IndexError.new if offset < 0 || offset + 4 > @bytes.size
        v = 0_u32
        Intrinsics.memcpy(pointerof(v).as(Void*), (@bytes.to_unsafe + offset).as(Void*), 4_u64, false)
        v
      {% else %}
        IO::ByteFormat::LittleEndian.decode(UInt32, @bytes[offset, 4])
      {% end %}
    end

    @[AlwaysInline]
    def read_i32(offset : Int32) : Int32
      {% unless flag?(:big_endian) %}
        raise IndexError.new if offset < 0 || offset + 4 > @bytes.size
        v = 0_i32
        Intrinsics.memcpy(pointerof(v).as(Void*), (@bytes.to_unsafe + offset).as(Void*), 4_u64, false)
        v
      {% else %}
        IO::ByteFormat::LittleEndian.decode(Int32, @bytes[offset, 4])
      {% end %}
    end

    @[AlwaysInline]
    def read_u64(offset : Int32) : UInt64
      {% unless flag?(:big_endian) %}
        raise IndexError.new if offset < 0 || offset + 8 > @bytes.size
        v = 0_u64
        Intrinsics.memcpy(pointerof(v).as(Void*), (@bytes.to_unsafe + offset).as(Void*), 8_u64, false)
        v
      {% else %}
        IO::ByteFormat::LittleEndian.decode(UInt64, @bytes[offset, 8])
      {% end %}
    end

    @[AlwaysInline]
    def read_i64(offset : Int32) : Int64
      {% unless flag?(:big_endian) %}
        raise IndexError.new if offset < 0 || offset + 8 > @bytes.size
        v = 0_i64
        Intrinsics.memcpy(pointerof(v).as(Void*), (@bytes.to_unsafe + offset).as(Void*), 8_u64, false)
        v
      {% else %}
        IO::ByteFormat::LittleEndian.decode(Int64, @bytes[offset, 8])
      {% end %}
    end

    @[AlwaysInline]
    def read_f32(offset : Int32) : Float32
      {% unless flag?(:big_endian) %}
        raise IndexError.new if offset < 0 || offset + 4 > @bytes.size
        v = 0.0_f32
        Intrinsics.memcpy(pointerof(v).as(Void*), (@bytes.to_unsafe + offset).as(Void*), 4_u64, false)
        v
      {% else %}
        IO::ByteFormat::LittleEndian.decode(Float32, @bytes[offset, 4])
      {% end %}
    end

    @[AlwaysInline]
    def read_f64(offset : Int32) : Float64
      {% unless flag?(:big_endian) %}
        raise IndexError.new if offset < 0 || offset + 8 > @bytes.size
        v = 0.0_f64
        Intrinsics.memcpy(pointerof(v).as(Void*), (@bytes.to_unsafe + offset).as(Void*), 8_u64, false)
        v
      {% else %}
        IO::ByteFormat::LittleEndian.decode(Float64, @bytes[offset, 8])
      {% end %}
    end
  end
end
