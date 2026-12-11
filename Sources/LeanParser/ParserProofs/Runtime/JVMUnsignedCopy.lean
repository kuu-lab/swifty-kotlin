import ParserProofs.JVMUnsignedConversions

namespace ParserProofs.Runtime.JVMUnsignedCopy

structure Input where
  typesDiffer : UInt8
  targetNullable : UInt8
  sourceReference : UInt8
  targetReference : UInt8
  sourceNullableUnsignedArray : UInt8
  targetNullableUnsignedArray : UInt8

structure Result where
  nullCheck : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  if JVMUnsignedConversions.needsNullCheck
      (input.typesDiffer != 0) (input.targetNullable != 0)
      (input.sourceReference != 0) (input.targetReference != 0)
      (input.sourceNullableUnsignedArray != 0) (input.targetNullableUnsignedArray != 0)
  then ⟨1⟩ else ⟨0⟩

end ParserProofs.Runtime.JVMUnsignedCopy
