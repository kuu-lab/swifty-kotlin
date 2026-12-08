/-
Record-shaped property-delegate receiver selection for the generated word binding.
-/
import ParserProofs.PropertyDelegateThisRef

namespace ParserProofs.Runtime.PropertyDelegateThisRef

open ParserProofs.PropertyDelegateThisRef

structure SelectionInput where
  receiverSubtypes : Array UInt64
  operation : UInt8
  propertyIsLocal : Bool
  hasExtensionReceiver : Bool
  ownerKind : UInt8
  hasImplicitReceiver : Bool

structure SelectionResult where
  route : UInt8
  receiverIndexPlusOne : UInt64
  valid : UInt8

private def decodeOperation (tag : UInt8) : Option Operation :=
  match tag.toNat with
  | 0 => some .accessor
  | 1 => some .provideDelegate
  | _ => none

private def decodeOwnerKind (tag : UInt8) : Option OwnerKind :=
  match tag.toNat with
  | 0 => some .none
  | 1 => some .class_
  | 2 => some .interface
  | 3 => some .object
  | 4 => some .enumClass
  | 5 => some .other
  | _ => none

private def routeCode : Route → UInt8
  | .nullableAny => 0
  | .extensionReceiver => 1
  | .implicitReceiver => 2
  | .ownerTypeEmptyArgs => 3
  | .ownerTypeTypeParameterArgs => 4
  | .dispatchReceiver => 5

private def indexPlusOne : Option Nat → UInt64
  | some index => UInt64.ofNat (index + 1)
  | none => 0

-- @describe word
def run (input : SelectionInput) : SelectionResult :=
  match decodeOperation input.operation, decodeOwnerKind input.ownerKind with
  | some operation, some owner =>
      let receiverSubtypes := input.receiverSubtypes.toList.map (· != 0)
      let plan := selectPlan operation input.propertyIsLocal input.hasExtensionReceiver
        input.hasImplicitReceiver owner receiverSubtypes
      ⟨routeCode plan.route, indexPlusOne plan.receiverIndex, 1⟩
  | _, _ => ⟨0, 0, 0⟩

end ParserProofs.Runtime.PropertyDelegateThisRef
