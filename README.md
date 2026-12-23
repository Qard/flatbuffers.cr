# flatbuffers.cr

Zero-dependency FlatBuffers binary builder and zero-copy table reader for Crystal.

## Features

- **Zero third-party dependencies** — Crystal standard library only.
- **Full FlatBuffers wire format support**:
  - Back-to-front `FlatBuffers::Builder` with automatic alignment, vtable deduplication, trailing-default vtable trimming, optional `force_defaults`, and scratch-buffer / zero-copy `finish_slice` support.
  - Zero-copy `FlatBuffers::Table` reader operating directly over an immutable `Bytes` slice.
  - All scalar types (`bool`, `u8`, `i8`, `u16`, `i16`, `u32`, `i32`, `u64`, `i64`, `f32`, `f64`), UTF-8 strings, raw byte vectors, string vectors (`get_string_vector`), `Int64` vectors, table vectors, nested tables, unions, and aligned inline structs.
- **Hardened bounds checking** — All root offsets, vtable offsets, string lengths, sub-table offsets, and vector byte spans are validated against the backing buffer to prevent out-of-bounds reads and allocation bombs, raising `FlatBuffers::Error`.

## Installation

Add the dependency to your `shard.yml`:

```yaml
dependencies:
  flatbuffers:
    github: Qard/flatbuffers.cr
```

Then run `shards install`.

## Usage

```crystal
require "flatbuffers"

# Build a FlatBuffers payload
fb = FlatBuffers::Builder.new
name_off = fb.create_string("hello flatbuffers")
tags_off = fb.create_string_vector(["crystal", "zero-copy"])
raw_off = fb.create_byte_vector(Bytes[1_u8, 2_u8, 3_u8])

fb.start_object(4)
fb.add_uoffset(0, name_off)
fb.add_i32(1, 42, 0)
fb.add_uoffset(2, tags_off)
fb.add_uoffset(3, raw_off)
root = fb.end_object
bytes = fb.finish(root)

# Read back with zero-copy Table
tbl = FlatBuffers::Table.root(bytes)
tbl.get_string(0)        # => "hello flatbuffers"
tbl.get_i32(1, 0)        # => 42
tbl.get_string_vector(2) # => ["crystal", "zero-copy"]
tbl.get_byte_vector(3)   # => Bytes[1, 2, 3]
```

## Development

```bash
crystal tool format --check src spec
crystal spec
crystal spec -Dexecution_context
```

## License

MIT — see [LICENSE](LICENSE).
