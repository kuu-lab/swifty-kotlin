import ParserProofs.PropertyReferenceGetDelegatePlan

namespace ParserProofs.Runtime.PropertyReferenceGetDelegatePlanFFI

@[export kswiftk_lean_property_reference_get_delegate_plan_compute]
def compute
    (receiverArity hasParameterReceiver hasCapturedReceiver hasDelegateStorage ownerKind hasMemberStorageOffset hasStorageName : UInt8) : UInt8 :=
  let input : ParserProofs.PropertyReferenceGetDelegateInput := {
    receiverArity := receiverArity.toNat
    hasParameterReceiver := hasParameterReceiver != 0
    hasCapturedReceiver := hasCapturedReceiver != 0
    hasDelegateStorage := hasDelegateStorage != 0
    ownerKind := ownerKind.toNat
    hasMemberStorageOffset := hasMemberStorageOffset != 0
    hasStorageName := hasStorageName != 0
  }
  if receiverArity > 2 || ownerKind > 3 then
    255
  else
    ParserProofs.encodePropertyReferenceGetDelegatePlan (ParserProofs.propertyReferenceGetDelegatePlan input)

end ParserProofs.Runtime.PropertyReferenceGetDelegatePlanFFI
