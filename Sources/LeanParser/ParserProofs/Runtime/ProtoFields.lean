/-
Record-shaped protobuf field scan for the generated scan binding.
The trailing output array reproduces the legacy encoding:
[0, entryCount, (field, wire, value, payloadStart, payloadLength)...] on success,
or [errorCode, a, b] on failure.
-/
import ParserProofs.ProtoFields

namespace ParserProofs.Runtime.ProtoFields

open ParserProofs.ProtoFields

structure Input where
  bytes : ByteArray

structure Result where
  words : Array UInt64

private def entryWords (entry : Entry) : List UInt64 :=
  [UInt64.ofNat entry.field, UInt64.ofNat entry.wire, UInt64.ofNat entry.value,
    UInt64.ofNat entry.payloadStart, UInt64.ofNat entry.payloadLength]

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

-- @describe word
def run (input : Input) : Result :=
  let bytes := input.bytes.data.toList
  match scan ⟨bytes.length, fun index => (bytes.getD index 0).toNat⟩ with
  | .ok (entries, _) => Id.run do
    let mut words := #[0, UInt64.ofNat entries.length]
    for entry in entries do
      for word in entryWords entry do
        words := words.push word
    return ⟨words⟩
  | .error error =>
    ⟨(errorWords error).toArray⟩

end ParserProofs.Runtime.ProtoFields
