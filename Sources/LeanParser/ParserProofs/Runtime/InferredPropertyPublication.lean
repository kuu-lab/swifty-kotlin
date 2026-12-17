import ParserProofs.InferredPropertyPrecheckToPublication

namespace ParserProofs.Runtime.InferredPropertyPublication

open ParserProofs.InferredPropertyPublication

structure Input where
  hasDeclaredType : Bool
  hasBackingField : Bool
  hasReceiver : Bool
  hasDelegate : Bool
  hasInitializer : Bool
  isVar : Bool
  hasContextReceivers : Bool
  hasTypeParameters : Bool
  getterHasReturnType : Bool
  getterBody : AccessorBody
  hasSetter : Bool
  setterHasBody : Bool

structure Result where
  publication : Publication

-- @describe scalar
def run (input : Input) : Result :=
  ⟨select {
    hasDeclaredType := input.hasDeclaredType
    hasBackingField := input.hasBackingField
    hasReceiver := input.hasReceiver
    hasDelegate := input.hasDelegate
    hasInitializer := input.hasInitializer
    isVar := input.isVar
    hasContextReceivers := input.hasContextReceivers
    hasTypeParameters := input.hasTypeParameters
    getterHasReturnType := input.getterHasReturnType
    getterBody := input.getterBody
    hasSetter := input.hasSetter
    setterHasBody := input.setterHasBody
  }⟩

end ParserProofs.Runtime.InferredPropertyPublication
