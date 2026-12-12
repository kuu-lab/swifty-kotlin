import ParserProofs.SpecialBuiltinBarrierDefault

namespace ParserProofs.Runtime.SpecialBuiltinBarrierDefault

structure ScanInput where
  bytes : ByteArray
  ownerByteCount : Nat
  arity : Nat

structure ScanResult where
  tag : UInt64

-- @describe word
def run (input : ScanInput) : ScanResult := Id.run do
  if input.ownerByteCount > input.bytes.size then
    return ⟨0xffffffffffffffff⟩
  let some owner := String.fromUTF8? (input.bytes.extract 0 input.ownerByteCount)
    | return ⟨0xffffffffffffffff⟩
  let some name := String.fromUTF8? (input.bytes.extract input.ownerByteCount input.bytes.size)
    | return ⟨0xffffffffffffffff⟩
  return ⟨match ParserProofs.SpecialBuiltinBarrierDefault.select owner name input.arity with
    | none => 0
    | some .booleanFalse => 1
    | some .indexNegativeOne => 2
    | some .nullValue => 3⟩

end ParserProofs.Runtime.SpecialBuiltinBarrierDefault
