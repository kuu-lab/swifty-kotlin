import ParserProofs.JVMModifiedUTF8

namespace ParserProofs.Runtime.JVMModifiedUTF8FFI

open ParserProofs.JVMModifiedUTF8

@[extern "kswiftk_lean_jvm_mutf8_read_byte"]
opaque readByte (input index : USize) : UInt8

@[extern "kswiftk_lean_jvm_mutf8_read_unit"]
opaque readUnit (input index : USize) : UInt16

@[extern "kswiftk_lean_jvm_mutf8_write_byte"]
opaque writeByte (output index : USize) (value : UInt8) : IO Unit

@[extern "kswiftk_lean_jvm_mutf8_write_unit"]
opaque writeUnit (output index : USize) (value : UInt16) : IO Unit

-- Successful calls return the output count. Rejection starts above the u2 range.
private def rejected : UInt64 := UInt64.ofNat (maxByteCount + 1)
private def bridgeFailure : UInt64 := UInt64.ofNat (2^64 - 1)

@[export kswiftk_lean_jvm_mutf8_encode]
def encodeBuffer (input count output capacity : USize) : IO UInt64 := do
  if count.toNat > maxByteCount then
    return rejected
  let mut units := []
  for index in [:count.toNat] do
    units := readUnit input (USize.ofNat (count.toNat - 1 - index)) :: units
  let some bytes := encodeClassfile units | return rejected
  let length := bytes.length
  if length > capacity.toNat then
    return bridgeFailure
  let mut index : USize := 0
  for byte in bytes do
    writeByte output index byte
    index := index + 1
  return UInt64.ofNat length

@[export kswiftk_lean_jvm_mutf8_decode]
def decodeBuffer (input count output capacity : USize) : IO UInt64 := do
  if count.toNat > maxByteCount then
    return bridgeFailure
  let mut bytes := []
  for index in [:count.toNat] do
    bytes := readByte input (USize.ofNat (count.toNat - 1 - index)) :: bytes
  match decode bytes with
  | .error consumed => return rejected + UInt64.ofNat consumed
  | .ok units =>
    let length := units.length
    if length > capacity.toNat then
      return bridgeFailure
    let mut index : USize := 0
    for unit in units do
      writeUnit output index unit
      index := index + 1
    return UInt64.ofNat length

end ParserProofs.Runtime.JVMModifiedUTF8FFI
