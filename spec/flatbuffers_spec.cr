require "./spec_helper"

describe FlatBuffers do
  describe "scalars and defaults" do
    it "round-trips all scalar types including min/max boundaries" do
      fb = FlatBuffers::Builder.new(16) # intentionally tiny to exercise repeated growth
      fb.start_object(12)
      fb.add_bool(0, true, false)
      fb.add_u8(1, UInt8::MAX, 0_u8)
      fb.add_i8(2, Int8::MIN, 0_i8)
      fb.add_u16(3, UInt16::MAX, 0_u16)
      fb.add_i16(4, Int16::MIN, 0_i16)
      fb.add_u32(5, UInt32::MAX, 0_u32)
      fb.add_i32(6, Int32::MIN, 0_i32)
      fb.add_u64(7, UInt64::MAX, 0_u64)
      fb.add_i64(8, Int64::MIN, 0_i64)
      fb.add_f32(9, -3.25_f32, 0.0_f32)
      fb.add_f64(10, 123456.7890125_f64, 0.0_f64)
      fb.add_i32(11, 77, 77) # equals default -> omitted
      root = fb.end_object
      bytes = fb.finish(root)

      tbl = FlatBuffers::Table.root(bytes)
      tbl.get_bool(0, false).should be_true
      tbl.get_u8(1, 0_u8).should eq(UInt8::MAX)
      tbl.get_i8(2, 0_i8).should eq(Int8::MIN)
      tbl.get_u16(3, 0_u16).should eq(UInt16::MAX)
      tbl.get_i16(4, 0_i16).should eq(Int16::MIN)
      tbl.get_u32(5, 0_u32).should eq(UInt32::MAX)
      tbl.get_i32(6, 0_i32).should eq(Int32::MIN)
      tbl.get_u64(7, 0_u64).should eq(UInt64::MAX)
      tbl.get_i64(8, 0_i64).should eq(Int64::MIN)
      tbl.get_f32(9, 0.0_f32).should eq(-3.25_f32)
      tbl.get_f64(10, 0.0_f64).should eq(123456.7890125_f64)
      tbl.field_pos(11).should eq(0)
      tbl.get_i32(11, 77).should eq(77)

      # Out-of-vtable-range slots return defaults cleanly
      tbl.field_pos(50).should eq(0)
      tbl.get_bool(50, true).should be_true
      tbl.get_u8(50, 9_u8).should eq(9_u8)
      tbl.get_i8(50, -9_i8).should eq(-9_i8)
      tbl.get_u16(50, 900_u16).should eq(900_u16)
      tbl.get_i16(50, -900_i16).should eq(-900_i16)
      tbl.get_u32(50, 90_000_u32).should eq(90_000_u32)
      tbl.get_i32(50, -90_000).should eq(-90_000)
      tbl.get_u64(50, 9_000_000_000_u64).should eq(9_000_000_000_u64)
      tbl.get_i64(50, -9_000_000_000_i64).should eq(-9_000_000_000_i64)
      tbl.get_f32(50, 1.5_f32).should eq(1.5_f32)
      tbl.get_f64(50, -2.5_f64).should eq(-2.5_f64)
    end

    it "emits default values when force_defaults is enabled" do
      fb = FlatBuffers::Builder.new
      fb.force_defaults = true
      fb.start_object(3)
      fb.add_bool(0, false, false)
      fb.add_i32(1, 0, 0)
      fb.add_f64(2, 0.0_f64, 0.0_f64)
      root = fb.end_object
      bytes = fb.finish(root)

      tbl = FlatBuffers::Table.root(bytes)
      tbl.field_pos(0).should be > 0
      tbl.field_pos(1).should be > 0
      tbl.field_pos(2).should be > 0
      tbl.get_bool(0, true).should be_false
      tbl.get_i32(1, 99).should eq(0)
      tbl.get_f64(2, 99.0_f64).should eq(0.0_f64)
    end
  end

  describe "strings, byte vectors, string vectors, and i64 vectors" do
    it "round-trips UTF-8 strings, empty strings, and absent strings with null termination" do
      fb = FlatBuffers::Builder.new(32)
      s1 = fb.create_string("hello flatbuffers 🚀")
      s2 = fb.create_string("")

      fb.start_object(3)
      fb.add_uoffset(0, s1)
      fb.add_uoffset(1, s2)
      # slot 2 left unset
      root = fb.end_object
      bytes = fb.finish(root)

      tbl = FlatBuffers::Table.root(bytes)
      tbl.get_string(0).should eq("hello flatbuffers 🚀")
      tbl.get_string(1).should eq("")
      tbl.get_string(2).should be_nil

      # Verify null terminator after string bytes
      fpos = tbl.field_pos(0)
      str_pos = fpos + tbl.read_u32(fpos).to_i32
      slen = tbl.read_u32(str_pos).to_i32
      bytes[str_pos + 4 + slen].should eq(0_u8)
    end

    it "round-trips byte vectors (zero-copy), empty byte vectors, and absent byte vectors" do
      payload = Bytes[0x00_u8, 0x01_u8, 0x7F_u8, 0x80_u8, 0xFF_u8, 0x42_u8]
      fb = FlatBuffers::Builder.new
      bv1 = fb.create_byte_vector(payload)
      bv2 = fb.create_byte_vector(Bytes.empty)

      fb.start_object(3)
      fb.add_uoffset(0, bv1)
      fb.add_uoffset(1, bv2)
      root = fb.end_object
      bytes = fb.finish(root)

      tbl = FlatBuffers::Table.root(bytes)
      got1 = tbl.get_byte_vector(0).not_nil!
      got1.should eq(payload)
      # Zero-copy slice directly into backing buffer
      (got1.to_unsafe.address >= bytes.to_unsafe.address).should be_true
      (got1.to_unsafe.address + got1.size <= bytes.to_unsafe.address + bytes.size).should be_true

      got2 = tbl.get_byte_vector(1).not_nil!
      got2.should eq(Bytes.empty)
      tbl.get_byte_vector(2).should be_nil
    end

    it "round-trips string vectors via get_string_vector" do
      expected = ["alpha", "", "beta-longer-string", "utf8-日本語-🎉", "omega"]
      fb = FlatBuffers::Builder.new(24)
      sv = fb.create_string_vector(expected)
      empty_sv = fb.create_string_vector([] of String)

      fb.start_object(3)
      fb.add_uoffset(0, sv)
      fb.add_uoffset(1, empty_sv)
      root = fb.end_object
      bytes = fb.finish(root)

      tbl = FlatBuffers::Table.root(bytes)
      tbl.get_string_vector(0).should eq(expected)
      tbl.get_string_vector(1).should eq([] of String)
      tbl.get_string_vector(2).should eq([] of String)
    end

    it "round-trips Int64 vectors and absent vectors" do
      nums = [0_i64, -1_i64, 42_i64, Int64::MIN, Int64::MAX]
      fb = FlatBuffers::Builder.new
      vec = fb.create_i64_vector(nums)
      empty_vec = fb.create_i64_vector([] of Int64)

      fb.start_object(3)
      fb.add_uoffset(0, vec)
      fb.add_uoffset(1, empty_vec)
      root = fb.end_object
      bytes = fb.finish(root)

      tbl = FlatBuffers::Table.root(bytes)
      tbl.get_i64_vector(0).should eq(nums)
      tbl.get_i64_vector(1).should eq([] of Int64)
      tbl.get_i64_vector(2).should eq([] of Int64)
    end
  end

  describe "nested tables, unions, and inline structs" do
    it "round-trips nested tables, table vectors, inline structs, and aligned struct vectors" do
      fb = FlatBuffers::Builder.new(32)

      # Leaf table
      leaf_tag = fb.create_string("leaf")
      fb.start_object(2)
      fb.add_uoffset(0, leaf_tag)
      fb.add_i64(1, 9_876_543_210_i64, 0_i64)
      leaf = fb.end_object

      # Two sibling tables inside a vector
      c1_name = fb.create_string("child-1")
      fb.start_object(2)
      fb.add_uoffset(0, c1_name)
      fb.add_i32(1, 100, 0)
      c1 = fb.end_object

      c2_name = fb.create_string("child-2")
      fb.start_object(2)
      fb.add_uoffset(0, c2_name)
      fb.add_i32(1, 200, 0)
      c2 = fb.end_object

      children_vec = fb.create_offset_vector([c1, c2])

      # Vector of 16-byte aligned structs (pair of Int64)
      fb.start_vector(16, 2, 8)
      fb.place_i64(44_i64)
      fb.place_i64(33_i64)
      fb.place_i64(22_i64)
      fb.place_i64(11_i64)
      structs_vec = fb.end_vector(2)

      # Root table
      fb.start_object(5)
      fb.add_uoffset(0, leaf)
      fb.add_uoffset(1, children_vec)
      fb.add_uoffset(2, structs_vec)
      # slot 3 absent nested table
      # slot 4 inline struct (8 bytes: Int32 + Int32)
      fb.prep(4, 8)
      fb.place_i32(999)
      fb.place_i32(888)
      fb.add_struct(4, fb.current_offset)
      root = fb.end_object
      bytes = fb.finish(root)

      tbl = FlatBuffers::Table.root(bytes)
      got_leaf = tbl.get_table(0).not_nil!
      got_leaf.get_string(0).should eq("leaf")
      got_leaf.get_i64(1).should eq(9_876_543_210_i64)

      kids = tbl.get_table_vector(1)
      kids.size.should eq(2)
      kids[0].get_string(0).should eq("child-1")
      kids[0].get_i32(1).should eq(100)
      kids[1].get_string(0).should eq("child-2")
      kids[1].get_i32(1).should eq(200)

      sinfo = tbl.vector_info(2, elem_size: 16).not_nil!
      sinfo[1].should eq(2)
      (sinfo[0] % 8).should eq(0)
      tbl.read_i64(sinfo[0]).should eq(11_i64)
      tbl.read_i64(sinfo[0] + 8).should eq(22_i64)
      tbl.read_i64(sinfo[0] + 16).should eq(33_i64)
      tbl.read_i64(sinfo[0] + 24).should eq(44_i64)

      tbl.get_table(3).should be_nil
      tbl.get_table_vector(3).should eq([] of FlatBuffers::Table)
      tbl.get_struct_pos(3).should be_nil

      inline_pos = tbl.get_struct_pos(4).not_nil!
      tbl.read_i32(inline_pos).should eq(888)
      tbl.read_i32(inline_pos + 4).should eq(999)
    end

    it "round-trips FlatBuffers unions (type tag + payload table)" do
      # Union tags: 0 = NONE, 1 = IntPayload, 2 = StringPayload
      fb = FlatBuffers::Builder.new

      # Variant 1: IntPayload
      fb.start_object(1)
      fb.add_i64(0, -42_000_i64, 0_i64)
      int_payload = fb.end_object

      fb.start_object(2)
      fb.add_u8(0, 1_u8, 0_u8) # union type tag
      fb.add_uoffset(1, int_payload)
      env1 = fb.end_object

      # Variant 2: StringPayload
      msg_off = fb.create_string("union-message")
      fb.start_object(1)
      fb.add_uoffset(0, msg_off)
      str_payload = fb.end_object

      fb.start_object(2)
      fb.add_u8(0, 2_u8, 0_u8)
      fb.add_uoffset(1, str_payload)
      env2 = fb.end_object

      # Variant 0: NONE
      fb.start_object(2)
      fb.add_u8(0, 0_u8, 0_u8)
      env3 = fb.end_object

      envs = fb.create_offset_vector([env1, env2, env3])
      fb.start_object(1)
      fb.add_uoffset(0, envs)
      root = fb.end_object
      bytes = fb.finish(root)

      tbl = FlatBuffers::Table.root(bytes)
      items = tbl.get_table_vector(0)
      items.size.should eq(3)

      items[0].get_u8(0).should eq(1_u8)
      items[0].get_table(1).not_nil!.get_i64(0).should eq(-42_000_i64)

      items[1].get_u8(0).should eq(2_u8)
      items[1].get_table(1).not_nil!.get_string(0).should eq("union-message")

      items[2].get_u8(0).should eq(0_u8)
      items[2].get_table(1).should be_nil
    end
  end

  describe "vtable deduplication and builder buffers" do
    it "deduplicates identical vtables across tables with matching layouts" do
      fb = FlatBuffers::Builder.new

      s1 = fb.create_string("first")
      fb.start_object(3)
      fb.add_uoffset(0, s1)
      fb.add_i32(1, 10, 0)
      # slot 2 unset (trailing slot trimmed)
      t1 = fb.end_object

      s2 = fb.create_string("second-different-length")
      fb.start_object(3)
      fb.add_uoffset(0, s2)
      fb.add_i32(1, 20, 0)
      t2 = fb.end_object

      # Third table has a different layout (slot 2 populated)
      s3 = fb.create_string("third")
      fb.start_object(3)
      fb.add_uoffset(0, s3)
      fb.add_i32(1, 30, 0)
      fb.add_bool(2, true, false)
      t3 = fb.end_object

      vec = fb.create_offset_vector([t1, t2, t3])
      fb.start_object(1)
      fb.add_uoffset(0, vec)
      root = fb.end_object
      bytes = fb.finish(root)

      tbl = FlatBuffers::Table.root(bytes)
      items = tbl.get_table_vector(0)
      items[0].vtable_pos.should eq(items[1].vtable_pos)
      items[2].vtable_pos.should_not eq(items[0].vtable_pos)

      # Verify trimmed vtable length for t1/t2: header (4 bytes) + 2 slots (4 bytes) = 8 bytes
      tbl.read_u16(items[0].vtable_pos).should eq(8_u16)
      # Verify vtable length for t3: header (4 bytes) + 3 slots (6 bytes) = 10 bytes
      tbl.read_u16(items[2].vtable_pos).should eq(10_u16)
    end

    it "supports scratch-buffer initialization and zero-copy finish_slice" do
      scratch = Bytes.new(512)
      fb = FlatBuffers::Builder.new(scratch)
      s = fb.create_string("from-scratch")
      fb.start_object(2)
      fb.add_uoffset(0, s)
      fb.add_i32(1, 123, 0)
      root = fb.end_object
      slice = fb.finish_slice(root)

      # Aliases scratch buffer when it fits
      (slice.to_unsafe.address >= scratch.to_unsafe.address).should be_true
      (slice.to_unsafe.address + slice.size <= scratch.to_unsafe.address + scratch.size).should be_true

      tbl = FlatBuffers::Table.root(slice)
      tbl.get_string(0).should eq("from-scratch")
      tbl.get_i32(1).should eq(123)

      # Tiny scratch buffer (< 16 bytes) transparently allocates and grows
      tiny = Bytes.new(4)
      fb2 = FlatBuffers::Builder.new(tiny)
      big = fb2.create_string("a" * 200)
      fb2.start_object(1)
      fb2.add_uoffset(0, big)
      bytes2 = fb2.finish(fb2.end_object)
      FlatBuffers::Table.root(bytes2).get_string(0).should eq("a" * 200)
    end
  end

  describe "builder state and reader bounds errors" do
    it "raises FlatBuffers::Error on invalid Builder state transitions" do
      fb = FlatBuffers::Builder.new
      expect_raises(FlatBuffers::Error, /not yet finished/) { fb.finished_bytes }
      expect_raises(FlatBuffers::Error, /without start_object/) { fb.end_object }
      expect_raises(FlatBuffers::Error, /without start_vector/) { fb.end_vector }

      fb.start_object(1)
      expect_raises(FlatBuffers::Error, /cannot nest objects/) { fb.start_object(1) }
      expect_raises(FlatBuffers::Error, /cannot nest vectors/) { fb.start_vector(4, 1, 4) }
      expect_raises(FlatBuffers::Error, /inline struct/) { fb.add_struct(0, fb.current_offset + 8_u32) }
      fb.end_object
    end

    it "raises FlatBuffers::Error on truncated or out-of-bounds root/table/vtable offsets" do
      # Buffer too small
      expect_raises(FlatBuffers::Error, /too small/) { FlatBuffers::Table.root(Bytes.empty) }
      expect_raises(FlatBuffers::Error, /too small/) { FlatBuffers::Table.root(Bytes[1_u8, 2_u8, 3_u8]) }

      # Root offset < 4
      bad_root_low = Bytes.new(8, 0_u8)
      IO::ByteFormat::LittleEndian.encode(2_u32, bad_root_low[0, 4])
      expect_raises(FlatBuffers::Error, /root offset/) { FlatBuffers::Table.root(bad_root_low) }

      # Root offset past end
      bad_root_hi = Bytes.new(8, 0_u8)
      IO::ByteFormat::LittleEndian.encode(100_u32, bad_root_hi[0, 4])
      expect_raises(FlatBuffers::Error, /root offset/) { FlatBuffers::Table.root(bad_root_hi) }

      # Invalid Table.new pos
      expect_raises(FlatBuffers::Error, /table position/) { FlatBuffers::Table.new(Bytes.new(8, 0_u8), -1) }
      expect_raises(FlatBuffers::Error, /table position/) { FlatBuffers::Table.new(Bytes.new(8, 0_u8), 6) }

      # Corrupt vtable soffset pointing out of bounds
      bad_vt = Bytes.new(12, 0_u8)
      IO::ByteFormat::LittleEndian.encode(4_u32, bad_vt[0, 4])   # root at 4
      IO::ByteFormat::LittleEndian.encode(100_i32, bad_vt[4, 4]) # vtable_pos = 4 - 100 = -96
      tbl = FlatBuffers::Table.root(bad_vt)
      expect_raises(FlatBuffers::Error, /vtable position/) { tbl.vtable_pos }

      # Corrupt vtable length (< 4)
      bad_vt_len = Bytes.new(16, 0_u8)
      IO::ByteFormat::LittleEndian.encode(8_u32, bad_vt_len[0, 4]) # root at 8
      IO::ByteFormat::LittleEndian.encode(4_i32, bad_vt_len[8, 4]) # vtable at 4
      IO::ByteFormat::LittleEndian.encode(2_u16, bad_vt_len[4, 2]) # vt_len = 2 (< 4)
      expect_raises(FlatBuffers::Error, /vtable length/) { FlatBuffers::Table.root(bad_vt_len).field_pos(0) }

      # Corrupt vtable length exceeding buffer
      IO::ByteFormat::LittleEndian.encode(500_u16, bad_vt_len[4, 2])
      expect_raises(FlatBuffers::Error, /vtable length/) { FlatBuffers::Table.root(bad_vt_len).field_pos(0) }

      # Corrupt field offset exceeding buffer
      bad_field = Bytes.new(16, 0_u8)
      IO::ByteFormat::LittleEndian.encode(10_u32, bad_field[0, 4])  # root at 10
      IO::ByteFormat::LittleEndian.encode(6_i32, bad_field[10, 4])  # vtable at 4
      IO::ByteFormat::LittleEndian.encode(6_u16, bad_field[4, 2])   # vt_len = 6 (1 slot)
      IO::ByteFormat::LittleEndian.encode(4_u16, bad_field[6, 2])   # obj_size = 4
      IO::ByteFormat::LittleEndian.encode(999_u16, bad_field[8, 2]) # field 0 rel = 999
      expect_raises(FlatBuffers::Error, /field offset/) { FlatBuffers::Table.root(bad_field).field_pos(0) }
    end

    it "raises FlatBuffers::Error on corrupt string, sub-table, and vector lengths/offsets" do
      # Build a valid table with string, sub-table, string vector, and table vector, then corrupt copies
      fb = FlatBuffers::Builder.new
      s = fb.create_string("hello")
      sv = fb.create_string_vector(["one", "two"])

      fb.start_object(1)
      fb.add_i32(0, 5, 0)
      sub = fb.end_object
      tv = fb.create_offset_vector([sub])

      fb.start_object(4)
      fb.add_uoffset(0, s)
      fb.add_uoffset(1, sub)
      fb.add_uoffset(2, sv)
      fb.add_uoffset(3, tv)
      valid = fb.finish(fb.end_object)

      base_tbl = FlatBuffers::Table.root(valid)

      # 1) Corrupt string length to huge value
      corrupt_str_len = valid.dup
      fpos = base_tbl.field_pos(0)
      str_pos = fpos + base_tbl.read_u32(fpos).to_i32
      IO::ByteFormat::LittleEndian.encode(999_999_u32, corrupt_str_len[str_pos, 4])
      expect_raises(FlatBuffers::Error, /string length/) { FlatBuffers::Table.root(corrupt_str_len).get_string(0) }

      # 2) Corrupt string offset past end
      corrupt_str_off = valid.dup
      IO::ByteFormat::LittleEndian.encode(999_999_u32, corrupt_str_off[fpos, 4])
      expect_raises(FlatBuffers::Error, /string offset/) { FlatBuffers::Table.root(corrupt_str_off).get_string(0) }

      # 3) Corrupt sub-table offset past end
      corrupt_sub = valid.dup
      sub_fpos = base_tbl.field_pos(1)
      IO::ByteFormat::LittleEndian.encode(999_999_u32, corrupt_sub[sub_fpos, 4])
      expect_raises(FlatBuffers::Error, /sub-table offset/) { FlatBuffers::Table.root(corrupt_sub).get_table(1) }

      # 4) Corrupt vector length (OOM bomb)
      corrupt_vec_len = valid.dup
      sv_fpos = base_tbl.field_pos(2)
      sv_pos = sv_fpos + base_tbl.read_u32(sv_fpos).to_i32
      IO::ByteFormat::LittleEndian.encode(100_000_000_u32, corrupt_vec_len[sv_pos, 4])
      expect_raises(FlatBuffers::Error, /vector length/) { FlatBuffers::Table.root(corrupt_vec_len).get_string_vector(2) }

      # 5) Corrupt string vector element offset past end
      corrupt_sv_elem_off = valid.dup
      IO::ByteFormat::LittleEndian.encode(999_999_u32, corrupt_sv_elem_off[sv_pos + 4, 4])
      expect_raises(FlatBuffers::Error, /string vector element offset/) do
        FlatBuffers::Table.root(corrupt_sv_elem_off).get_string_vector(2)
      end

      # 6) Corrupt string vector element length past end
      corrupt_sv_elem_len = valid.dup
      elem0_pos = sv_pos + 4 + base_tbl.read_u32(sv_pos + 4).to_i32
      IO::ByteFormat::LittleEndian.encode(999_999_u32, corrupt_sv_elem_len[elem0_pos, 4])
      expect_raises(FlatBuffers::Error, /string vector element length/) do
        FlatBuffers::Table.root(corrupt_sv_elem_len).get_string_vector(2)
      end

      # 7) Corrupt table vector element offset past end
      corrupt_tv_elem = valid.dup
      tv_fpos = base_tbl.field_pos(3)
      tv_pos = tv_fpos + base_tbl.read_u32(tv_fpos).to_i32
      IO::ByteFormat::LittleEndian.encode(999_999_u32, corrupt_tv_elem[tv_pos + 4, 4])
      expect_raises(FlatBuffers::Error, /table vector element offset/) do
        FlatBuffers::Table.root(corrupt_tv_elem).get_table_vector(3)
      end
    end
  end

  describe "concurrency" do
    it "safely builds and reads FlatBuffers concurrently across fibers" do
      fibers = 12
      ch = Channel(Bool).new(fibers)

      fibers.times do |idx|
        spawn do
          ok = true
          25.times do |iter|
            fb = FlatBuffers::Builder.new(64)
            tags = fb.create_string_vector(["fiber-#{idx}", "iter-#{iter}", "payload"])
            raw = Bytes.new(32) { |b| ((idx + iter + b) & 0xFF).to_u8 }
            raw_off = fb.create_byte_vector(raw)
            name = fb.create_string("worker-#{idx}-#{iter}")

            fb.start_object(4)
            fb.add_uoffset(0, name)
            fb.add_i64(1, (idx * 1000 + iter).to_i64, 0_i64)
            fb.add_uoffset(2, tags)
            fb.add_uoffset(3, raw_off)
            bytes = fb.finish(fb.end_object)

            tbl = FlatBuffers::Table.root(bytes)
            if tbl.get_string(0) != "worker-#{idx}-#{iter}" ||
               tbl.get_i64(1) != (idx * 1000 + iter).to_i64 ||
               tbl.get_string_vector(2) != ["fiber-#{idx}", "iter-#{iter}", "payload"] ||
               tbl.get_byte_vector(3) != raw
              ok = false
              break
            end
          end
          ch.send(ok)
        end
      end

      fibers.times { ch.receive.should be_true }
    end
  end
end
