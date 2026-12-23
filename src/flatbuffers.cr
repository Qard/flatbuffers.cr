require "./flatbuffers/builder"
require "./flatbuffers/table"

# Pure-Crystal FlatBuffers binary builder and zero-copy table reader
# implementing the official FlatBuffers wire specification (little-endian
# scalars, vtables with deduplication, tables, vectors, strings, and aligned
# inline structs).
module FlatBuffers
  VERSION = "0.1.0"

  # Raised on invalid builder state or malformed/out-of-bounds FlatBuffers payloads.
  class Error < Exception
  end
end
