import ParserProofs.PropertyAccessorToStub

namespace ParserProofs.Runtime.PropertyFieldTarget

open ParserProofs.PropertyFieldTarget

structure Input where
  isExtension : Bool
  isDelegated : Bool
  hasAbstractModifier : Bool
  hasAbstractSymbol : Bool
  isInterfaceMember : Bool
  hasExplicitBackingField : Bool
  isMutable : Bool
  getterHasBody : Bool
  setterHasBody : Bool

structure Result where
  plan : Plan

-- @describe scalar
def run (input : Input) : Result :=
  ⟨plan {
    isExtension := input.isExtension
    isDelegated := input.isDelegated
    hasAbstractModifier := input.hasAbstractModifier
    hasAbstractSymbol := input.hasAbstractSymbol
    isInterfaceMember := input.isInterfaceMember
    hasExplicitBackingField := input.hasExplicitBackingField
    isMutable := input.isMutable
    getterHasBody := input.getterHasBody
    setterHasBody := input.setterHasBody
  }⟩

end ParserProofs.Runtime.PropertyFieldTarget
