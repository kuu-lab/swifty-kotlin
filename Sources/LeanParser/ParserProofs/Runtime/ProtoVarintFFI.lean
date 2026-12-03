import ParserProofs.ProtoVarint

set_option warningAsError true

namespace ParserProofs.Runtime.ProtoVarintFFI

@[extern "kswiftk_lean_proto_varint_read_byte"]
opaque readByte (context index : USize) : UInt8

@[extern "kswiftk_lean_proto_varint_write_value"]
opaque writeValue (context : USize) (value : UInt64) : IO Unit

@[export kswiftk_lean_proto_varint_compute]
def compute (context count : USize) : IO UInt64 := do
  let result := ProtoVarint.decode ⟨count.toNat, fun index => (readByte context (USize.ofNat index)).toNat⟩
  -- The low nibble carries the consumed byte count (at most ten).
  match result with
  | .success value next =>
    writeValue context (UInt64.ofNat value)
    return UInt64.ofNat next
  | .truncated next => return 16 + UInt64.ofNat next
  | .overflow next => return 32 + UInt64.ofNat next

end ParserProofs.Runtime.ProtoVarintFFI
