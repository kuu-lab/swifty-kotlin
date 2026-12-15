import ParserProofs.PropertyAccessorToStub

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
/-
Record-shaped property accessor slot planning for the generated word binding.
Input: startSlot, propertyCount, then per property (mutable, inheritedGetter+1,
inheritedSetter+1). Output: nextSlot followed by per-property (getterSlot,
setterSlot+1) — the original ABI's flat layout. Invalid inputs yield valid = 0.
-/

namespace ParserProofs.Runtime.PropertyAccessorSlotsScan

structure Input where
  values : Array UInt64

structure Result where
  valid : UInt8
  output : Array UInt64

private def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  values.getD index 0

private def decodeOptional (word : UInt64) : Option Nat :=
  if word == 0 then none else some (word.toNat - 1)

private def encodeOptional : Option Nat → UInt64
  | none => 0
  | some slot => UInt64.ofNat (slot + 1)

-- @describe word ParserProofs.Runtime.PropertyAccessorSlotsScan.run
def run (input : Input) : Result :=
  let values := input.values
  if values.size < 2 then ⟨0, #[]⟩ else
  let startSlot := (inputAt values 0).toNat
  let propertyCount := (inputAt values 1).toNat
  if values.size != 2 + 3 * propertyCount then ⟨0, #[]⟩ else
  let inputs := (List.range propertyCount).map fun index =>
    let base := 2 + index * 3
    ({ inheritedGetterSlot := decodeOptional (inputAt values (base + 1)),
       inheritedSetterSlot := decodeOptional (inputAt values (base + 2)),
       mutable := inputAt values base != 0 } : ParserProofs.PropertyAccessorSlots.AccessorInput)
  let plan := ParserProofs.PropertyAccessorSlots.plan inputs startSlot
  let rows := plan.assignments.flatMap fun assignment =>
    [UInt64.ofNat assignment.getterSlot, encodeOptional assignment.setterSlot]
  ⟨1, ([UInt64.ofNat plan.nextSlot] ++ rows).toArray⟩

end ParserProofs.Runtime.PropertyAccessorSlotsScan
end

section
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

-- @describe scalar ParserProofs.Runtime.PropertyFieldTarget.run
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
end

section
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

-- @describe scalar ParserProofs.Runtime.PropertyInitialization.run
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
end

section
namespace ParserProofs.Runtime.PropertyReferenceInterfaceRegistration

structure Input where
  methodKind : UInt8
  setterAvailable : UInt8
  implementationReturnsString : UInt8
  interfaceSignatureAvailable : UInt8

structure Result where
  tag : UInt8

-- @describe scalar ParserProofs.Runtime.PropertyReferenceInterfaceRegistration.run
def run (input : Input) : Result :=
  { tag := ParserProofs.PropertyReferenceInterfaceRegistration.routeTag
      (ParserProofs.PropertyReferenceInterfaceRegistration.select {
        methodKind := input.methodKind
        setterAvailable := input.setterAvailable
        implementationReturnsString := input.implementationReturnsString
        interfaceSignatureAvailable := input.interfaceSignatureAvailable
      }) }

end ParserProofs.Runtime.PropertyReferenceInterfaceRegistration
end

section
namespace ParserProofs.Runtime.PropertyStubCreatePlan

structure PlanInput where
  isLocal : UInt8
  ownerKind : UInt8
  hasExtensionReceiver : UInt8
  isMutable : UInt8
  wrapperAvailable : UInt8
  hasDelegateValue : UInt8

structure PlanResult where
  tag : UInt16

-- @describe scalar ParserProofs.Runtime.PropertyStubCreatePlan.run
def run (input : PlanInput) : PlanResult :=
  let decision := ParserProofs.PropertyStubCreatePlan.decide {
    isLocal := input.isLocal != 0
    ownerKind := input.ownerKind
    hasExtensionReceiver := input.hasExtensionReceiver != 0
    isMutable := input.isMutable != 0
    wrapperAvailable := input.wrapperAvailable != 0
    hasDelegateValue := input.hasDelegateValue != 0
  }
  ⟨ParserProofs.PropertyStubCreatePlan.encode decision⟩

end ParserProofs.Runtime.PropertyStubCreatePlan
end
