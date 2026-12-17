import ParserProofs.VirtualDispatchToFunction

namespace ParserProofs.Runtime.VirtualDispatchOwner

open VirtualDispatch

structure Input where
  ownerKind : OwnerKind
  memberExtensionProperty : Bool
  unownedExtension : Bool
  privateMember : Bool
  rangeReceiver : Bool
  rangeOwner : Bool
  jobCompletion : Bool
  opaqueCoroutineReceiver : Bool

structure Result where
  route : OwnerRoute

-- @describe scalar
def run (input : Input) : Result :=
  ⟨ownerRoute input.ownerKind input.memberExtensionProperty {
    unownedExtension := input.unownedExtension
    privateMember := input.privateMember
    rangeReceiver := input.rangeReceiver
    rangeOwner := input.rangeOwner
    jobCompletion := input.jobCompletion
    opaqueCoroutineReceiver := input.opaqueCoroutineReceiver
  }⟩

end ParserProofs.Runtime.VirtualDispatchOwner
