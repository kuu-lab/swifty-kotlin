import KIRProofs.PropertyReferenceLoweringPlans

set_option warningAsError true

section

/- Original module: PropertyReferenceGetDelegatePlanFFI. -/

namespace ParserProofs.Runtime.PropertyReferenceGetDelegatePlanFFI

structure Input where
  receiverArity : UInt8
  hasParameterReceiver : Bool
  hasCapturedReceiver : Bool
  hasDelegateStorage : Bool
  ownerKind : UInt8
  hasMemberStorageOffset : Bool
  hasStorageName : Bool

structure Result where
  receiverSource : ParserProofs.PropertyReferenceReceiverSource
  delegateSource : ParserProofs.PropertyReferenceDelegateSource
  valid : Bool

-- @describe scalar ParserProofs.Runtime.PropertyReferenceGetDelegatePlanFFI.run
def run (input : Input) : Result :=
  if input.receiverArity > 2 || input.ownerKind > 3 then
    ⟨.none, .null, false⟩
  else
    let plan := ParserProofs.propertyReferenceGetDelegatePlan {
      receiverArity := input.receiverArity.toNat
      hasParameterReceiver := input.hasParameterReceiver
      hasCapturedReceiver := input.hasCapturedReceiver
      hasDelegateStorage := input.hasDelegateStorage
      ownerKind := input.ownerKind.toNat
      hasMemberStorageOffset := input.hasMemberStorageOffset
      hasStorageName := input.hasStorageName
    }
    ⟨plan.receiverSource, plan.delegateSource, true⟩

-- Keep the original C entry and its permissive nonzero flag semantics for ABI compatibility.
@[export kswiftk_lean_property_reference_get_delegate_plan_compute]
def compute
    (receiverArity hasParameterReceiver hasCapturedReceiver hasDelegateStorage ownerKind hasMemberStorageOffset hasStorageName : UInt8) : UInt8 :=
  let result := run ⟨receiverArity, hasParameterReceiver != 0, hasCapturedReceiver != 0,
    hasDelegateStorage != 0, ownerKind, hasMemberStorageOffset != 0, hasStorageName != 0⟩
  if result.valid then
    ParserProofs.encodePropertyReferenceGetDelegatePlan ⟨result.receiverSource, result.delegateSource⟩
  else
    255

end ParserProofs.Runtime.PropertyReferenceGetDelegatePlanFFI

end

section

/- Original module: PropertyReferenceGetterRoute. -/

namespace ParserProofs.Runtime.PropertyReferenceGetterRoute

structure Input where
  cachedVirtualThunk : Bool
  virtualGetterAvailable : Bool
  sourceGetterAvailable : Bool
  externalGetterAvailable : Bool

structure Result where
  route : ParserProofs.PropertyReferenceGetterRoute

-- @describe scalar ParserProofs.Runtime.PropertyReferenceGetterRoute.run
def run (input : Input) : Result :=
  ⟨ParserProofs.selectPropertyReferenceGetter {
    cachedVirtualThunk := if input.cachedVirtualThunk then 1 else 0
    virtualGetterAvailable := if input.virtualGetterAvailable then 1 else 0
    sourceGetterAvailable := if input.sourceGetterAvailable then 1 else 0
    externalGetterAvailable := if input.externalGetterAvailable then 1 else 0
  }⟩

end ParserProofs.Runtime.PropertyReferenceGetterRoute

end
