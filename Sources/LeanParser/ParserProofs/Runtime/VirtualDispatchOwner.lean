import ParserProofs.VirtualDispatch

namespace ParserProofs.Runtime.VirtualDispatchOwner

open VirtualDispatch

structure Input where
  ownerKind : UInt8
  memberExtensionProperty : UInt8
  unownedExtension : UInt8
  privateMember : UInt8
  rangeReceiver : UInt8
  rangeOwner : UInt8
  jobCompletion : UInt8
  opaqueCoroutineReceiver : UInt8

structure Result where
  route : UInt8

def decodeOwner : UInt8 → OwnerKind
  | 1 => .nominalClass
  | 2 => .interface
  | 3 => .property
  | _ => .other

-- @describe scalar
def run (input : Input) : Result :=
  match ownerRoute (decodeOwner input.ownerKind) (input.memberExtensionProperty != 0) {
    unownedExtension := input.unownedExtension != 0
    privateMember := input.privateMember != 0
    rangeReceiver := input.rangeReceiver != 0
    rangeOwner := input.rangeOwner != 0
    jobCompletion := input.jobCompletion != 0
    opaqueCoroutineReceiver := input.opaqueCoroutineReceiver != 0
  } with
  | .direct => ⟨0⟩
  | .vtable => ⟨1⟩
  | .itable => ⟨2⟩
  | .extensionAccessor => ⟨3⟩

end ParserProofs.Runtime.VirtualDispatchOwner
