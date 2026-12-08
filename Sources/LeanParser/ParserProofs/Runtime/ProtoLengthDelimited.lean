import ParserProofs.ProtoFields

namespace ParserProofs.Runtime.ProtoLengthDelimited

structure ScanInput where
  bytes : ByteArray
  available : UInt64

structure ScanResult where
  outcome : UInt8
  payloadStart : UInt64
  payloadLength : UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let available := input.available.toNat
  if input.bytes.size != min 10 available then ⟨255, 0, 0⟩
  else match ProtoFields.readLengthDelimited ⟨available, fun index => (input.bytes.get! index).toNat⟩ 0 with
  | .ok parsed => ⟨0, UInt64.ofNat parsed.payloadStart, UInt64.ofNat parsed.payloadLength⟩
  | .error .truncatedVarint => ⟨1, 0, 0⟩
  | .error .overflowVarint => ⟨2, 0, 0⟩
  | .error .lengthTooLarge => ⟨3, 0, 0⟩
  | .error .truncatedLength => ⟨4, 0, 0⟩
  | .error _ => ⟨255, 0, 0⟩

end ParserProofs.Runtime.ProtoLengthDelimited
