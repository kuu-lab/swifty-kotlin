import ParserProofs.ProtoFields

set_option warningAsError true

namespace ParserProofs.Runtime.ProtoFieldsFFI

open ParserProofs.ProtoFields

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

private def errorWords : ScanError → List UInt64
  | .invalidTag tag => [1, UInt64.ofNat tag, 0]
  | .unsupportedWire wire field => [2, UInt64.ofNat wire, UInt64.ofNat field]
  | .truncatedVarint => [3, 0, 0]
  | .overflowVarint => [4, 0, 0]
  | .lengthTooLarge => [5, 0, 0]
  | .truncatedLength => [6, 0, 0]
  | .truncatedFixed32 => [7, 0, 0]
  | .truncatedFixed64 => [8, 0, 0]
  | .scanLimit => [9, 0, 0]

private def entryWords (entry : Entry) : List UInt64 :=
  [UInt64.ofNat entry.field, UInt64.ofNat entry.wire, UInt64.ofNat entry.value,
    UInt64.ofNat entry.payloadStart, UInt64.ofNat entry.payloadLength]

/-- Input words are the bytes of one protobuf message. A successful result is
    `[0, entryCount, field, wire, value, payloadStart, payloadLength, ...]`.
    Errors are `[code, detail0, detail1]`; length-delimited entries use the
    payload range in the original input, while scalar entries use `value`. -/
@[export kswiftk_lean_proto_fields_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let mut reversedBytes := []
  for index in List.range inputCount.toNat do
    let word := readInput context (UInt64.ofNat index)
    if word > 255 then
      throw (IO.userError "protobuf field input is not a byte sequence")
    reversedBytes := word.toNat :: reversedBytes
  let bytes := reversedBytes.reverse
  match scan ⟨bytes.length, fun index => bytes.getD index 0⟩ with
  | .ok (entries, _) =>
    writeAll context ([0, UInt64.ofNat entries.length] ++ entries.flatMap entryWords)
  | .error error =>
    writeAll context (errorWords error)

end ParserProofs.Runtime.ProtoFieldsFFI
