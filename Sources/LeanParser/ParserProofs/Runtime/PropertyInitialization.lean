import ParserProofs.PropertyAccessorToStub

namespace ParserProofs.Runtime.PropertyInitialization

open ParserProofs.PropertyInitialization

structure Input where
  modifiers : UInt32
  owner : Owner
  ownerIsExpect : Bool
  allowsImperativeInit : Bool
  defersInitialization : Bool
  hasInitializer : Bool
  hasDelegate : Bool
  hasExplicitBackingField : Bool
  isExtension : Bool
  isVar : Bool
  getter : Accessor
  setter : Accessor

structure Result where
  scansBackingField : Bool
  withoutBackingField : Diagnostic
  withBackingField : Diagnostic

-- @describe scalar
def run (input : Input) : Result :=
  let decision := plan {
    isAbstract := input.modifiers &&& ((1 : UInt32) <<< 6) != 0
    isLateinit := input.modifiers &&& ((1 : UInt32) <<< 28) != 0
    isExpect := input.modifiers &&& ((1 : UInt32) <<< 19) != 0
    isExternal := input.modifiers &&& ((1 : UInt32) <<< 18) != 0
    owner := input.owner
    ownerIsExpect := input.ownerIsExpect
    allowsImperativeInit := input.allowsImperativeInit
    defersInitialization := input.defersInitialization
    hasInitializer := input.hasInitializer
    hasDelegate := input.hasDelegate
    hasExplicitBackingField := input.hasExplicitBackingField
    isExtension := input.isExtension
    isVar := input.isVar
    getter := input.getter
    setter := input.setter }
  match decision with
  | .done diagnostic => ⟨false, diagnostic, .none⟩
  | .scan withoutField withField => ⟨true, withoutField, withField⟩

end ParserProofs.Runtime.PropertyInitialization
