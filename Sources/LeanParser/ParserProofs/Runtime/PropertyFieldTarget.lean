import ParserProofs.PropertyAccessorToStub

namespace ParserProofs.Runtime.PropertyFieldTarget

open ParserProofs.PropertyFieldTarget

structure Input where
  isExtension : UInt8
  isDelegated : UInt8
  hasAbstractModifier : UInt8
  hasAbstractSymbol : UInt8
  isInterfaceMember : UInt8
  hasExplicitBackingField : UInt8
  isMutable : UInt8
  getterHasBody : UInt8
  setterHasBody : UInt8

structure Result where
  plan : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  match plan {
    isExtension := input.isExtension != 0
    isDelegated := input.isDelegated != 0
    hasAbstractModifier := input.hasAbstractModifier != 0
    hasAbstractSymbol := input.hasAbstractSymbol != 0
    isInterfaceMember := input.isInterfaceMember != 0
    hasExplicitBackingField := input.hasExplicitBackingField != 0
    isMutable := input.isMutable != 0
    getterHasBody := input.getterHasBody != 0
    setterHasBody := input.setterHasBody != 0
  } with
  | .reject => ⟨0⟩
  | .allow => ⟨1⟩
  | .inspectAccessors => ⟨2⟩

end ParserProofs.Runtime.PropertyFieldTarget
