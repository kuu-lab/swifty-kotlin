/- Typed word-ABI bridge for extension-call explicit type argument shape. -/
import ParserProofs.ExtensionCallApplicability

namespace ParserProofs.Runtime.ExtensionCallTypeArguments

open ParserProofs.ExtensionCallApplicability

structure Input where
  hasExplicitTypeArgs : Bool
  isConstructor : Bool
  typeParameterCount : UInt64
  classTypeParameterCount : UInt64
  explicitTypeArgCount : UInt64

structure Result where
  accepted : Bool

-- @describe word
def run (input : Input) : Result :=
  ⟨explicitTypeArgsMatch
    input.hasExplicitTypeArgs input.isConstructor
    input.typeParameterCount.toNat input.classTypeParameterCount.toNat input.explicitTypeArgCount.toNat⟩

end ParserProofs.Runtime.ExtensionCallTypeArguments
