import ParserProofs.ConstructorFunctionConflict

namespace ParserProofs.Runtime.ConstructorFunctionConflict

open ParserProofs.ConstructorFunctionConflict

structure Input where
  isConstructor : UInt8
  isSynthetic : UInt8
  hasSource : UInt8
  isBundledStdlib : UInt8
  isLowPriority : UInt8
  isHidden : UInt8
  isExpect : UInt8
  isActual : UInt8
  hasParent : UInt8
  hasReceiver : UInt8
  hasContextReceivers : UInt8
  hasContextParameters : UInt8
  isJVMTarget : UInt8

structure Result where
  comparison : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  ⟨match comparison {
    isConstructor := input.isConstructor != 0
    isSynthetic := input.isSynthetic != 0
    hasSource := input.hasSource != 0
    isBundledStdlib := input.isBundledStdlib != 0
    isLowPriority := input.isLowPriority != 0
    isHidden := input.isHidden != 0
    isExpect := input.isExpect != 0
    isActual := input.isActual != 0
    hasParent := input.hasParent != 0
    hasReceiver := input.hasReceiver != 0
    hasContextReceivers := input.hasContextReceivers != 0
    hasContextParameters := input.hasContextParameters != 0
    isJVMTarget := input.isJVMTarget != 0
  } with
    | .excluded => 0
    | .constructor => 1
    | .source => 2
    | .sourceThenJVMErased => 3⟩

end ParserProofs.Runtime.ConstructorFunctionConflict
