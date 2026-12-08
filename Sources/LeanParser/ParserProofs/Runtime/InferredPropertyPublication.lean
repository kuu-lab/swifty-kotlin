import ParserProofs.InferredPropertyPublication

namespace ParserProofs.Runtime.InferredPropertyPublication

open ParserProofs.InferredPropertyPublication

structure Input where
  hasDeclaredType : UInt8
  hasBackingField : UInt8
  hasReceiver : UInt8
  hasDelegate : UInt8
  hasInitializer : UInt8
  isVar : UInt8
  hasContextReceivers : UInt8
  hasTypeParameters : UInt8
  getterHasReturnType : UInt8
  getterBody : UInt8
  hasSetter : UInt8
  setterHasBody : UInt8

structure Result where
  tag : UInt8

private def decodeAccessorBody : UInt8 → AccessorBody
  | 1 => .block
  | 2 => .expression
  | _ => .absentOrUnit

-- @describe scalar
def run (input : Input) : Result :=
  match select {
    hasDeclaredType := input.hasDeclaredType != 0
    hasBackingField := input.hasBackingField != 0
    hasReceiver := input.hasReceiver != 0
    hasDelegate := input.hasDelegate != 0
    hasInitializer := input.hasInitializer != 0
    isVar := input.isVar != 0
    hasContextReceivers := input.hasContextReceivers != 0
    hasTypeParameters := input.hasTypeParameters != 0
    getterHasReturnType := input.getterHasReturnType != 0
    getterBody := decodeAccessorBody input.getterBody
    hasSetter := input.hasSetter != 0
    setterHasBody := input.setterHasBody != 0
  } with
  | .ineligible => ⟨0⟩
  | .getter => ⟨1⟩
  | .initializer => ⟨2⟩

end ParserProofs.Runtime.InferredPropertyPublication
