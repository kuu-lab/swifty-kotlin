import ParserProofs.PropertyInitialization

namespace ParserProofs.Runtime.PropertyInitialization

open ParserProofs.PropertyInitialization

structure Input where
  modifiers : UInt32
  owner : UInt8
  ownerIsExpect : UInt8
  allowsImperativeInit : UInt8
  defersInitialization : UInt8
  hasInitializer : UInt8
  hasDelegate : UInt8
  hasExplicitBackingField : UInt8
  isExtension : UInt8
  isVar : UInt8
  getter : UInt8
  setter : UInt8

structure Result where
  scansBackingField : UInt8
  withoutBackingField : UInt8
  withBackingField : UInt8

private def decodeOwner : UInt8 → Owner
  | 0 => .file
  | 1 => .function
  | 2 => .nominal
  | 3 => .interface
  | _ => .annotationClass

private def decodeAccessor : UInt8 → Accessor
  | 0 => .absent
  | 1 => .bodiless
  | _ => .withBody

private def encodeDiagnostic : Diagnostic → UInt8
  | .none => 0
  | .extensionNeedsAccessors => 1
  | .mustInitialize => 2
  | .interfaceBackingField => 3
  | .mustInitializeOrBeAbstract => 4

-- @describe scalar
def run (input : Input) : Result :=
  let decision := plan {
    isAbstract := input.modifiers &&& ((1 : UInt32) <<< 6) != 0
    isLateinit := input.modifiers &&& ((1 : UInt32) <<< 28) != 0
    isExpect := input.modifiers &&& ((1 : UInt32) <<< 19) != 0
    isExternal := input.modifiers &&& ((1 : UInt32) <<< 18) != 0
    owner := decodeOwner input.owner
    ownerIsExpect := input.ownerIsExpect != 0
    allowsImperativeInit := input.allowsImperativeInit != 0
    defersInitialization := input.defersInitialization != 0
    hasInitializer := input.hasInitializer != 0
    hasDelegate := input.hasDelegate != 0
    hasExplicitBackingField := input.hasExplicitBackingField != 0
    isExtension := input.isExtension != 0
    isVar := input.isVar != 0
    getter := decodeAccessor input.getter
    setter := decodeAccessor input.setter }
  match decision with
  | .done diagnostic => ⟨0, encodeDiagnostic diagnostic, 0⟩
  | .scan withoutField withField => ⟨1, encodeDiagnostic withoutField, encodeDiagnostic withField⟩

end ParserProofs.Runtime.PropertyInitialization
