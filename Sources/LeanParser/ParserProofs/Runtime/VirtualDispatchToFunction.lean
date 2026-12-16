import ParserProofs.VirtualDispatchToFunction

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.VirtualDispatchItable

open VirtualDispatch

structure Input where
  receiverKind : InterfaceReceiver
  layoutStatus : UInt8
  hasSubtypes : Bool
  abstractMember : Bool
  synthetic : Bool
  hasInterfaceSlot : Bool

structure Result where
  route : ItableRoute

def decodeLayout (input : Input) : ReceiverLayout :=
  match input.layoutStatus with
  | 0 => .unqueried
  | 2 => .available input.synthetic input.hasInterfaceSlot
  | _ => .missing

-- @describe scalar ParserProofs.Runtime.VirtualDispatchItable.run
def run (input : Input) : Result :=
  ⟨itableRoute input.receiverKind {
    layout := decodeLayout input
    hasSubtypes := input.hasSubtypes
    abstractMember := input.abstractMember
  }⟩

end ParserProofs.Runtime.VirtualDispatchItable
end

section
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

-- @describe scalar ParserProofs.Runtime.VirtualDispatchOwner.run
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
end

section
namespace ParserProofs.Runtime.VirtualDispatchVtable

structure Input where
  extensionAccessor : UInt8
  anyRuntimeBridge : UInt8
  internalMember : UInt8
  finalMember : UInt8
  virtualMemberFlag : UInt8
  ownerHasSubtypes : UInt8
  ownerAbstract : UInt8
  ownerOpen : UInt8

structure Result where
  useVtable : UInt8

-- @describe scalar ParserProofs.Runtime.VirtualDispatchVtable.run
def run (input : Input) : Result :=
  ⟨if VirtualDispatch.usesVtable {
      extensionAccessor := input.extensionAccessor != 0
      anyRuntimeBridge := input.anyRuntimeBridge != 0
      internalMember := input.internalMember != 0
      finalMember := input.finalMember != 0
      virtualMemberFlag := input.virtualMemberFlag != 0
      ownerHasSubtypes := input.ownerHasSubtypes != 0
      ownerAbstract := input.ownerAbstract != 0
      ownerOpen := input.ownerOpen != 0
    } then 1 else 0⟩

end ParserProofs.Runtime.VirtualDispatchVtable
end

section
namespace ParserProofs.Runtime.VirtualFunctionReference

open ParserProofs.VirtualFunctionReference

structure Input where
  targetIsFunction : Bool
  hasSignature : Bool
  contextFree : Bool
  hasNoExtensionReceiver : Bool
  hasOwnerReceiverType : Bool
  ownerKind : OwnerKind
  parameterCountMatches : Bool
  ownerIsSyntheticOrImported : Bool
  isAddMember : Bool
  hasSingleValueParameter : Bool
  returnsBoolean : Bool
  runtimeBackedListMemberAvailable : Bool
  enumDispatchHelperAvailable : Bool
  virtualDispatchAvailable : Bool

structure Result where
  plan : Plan

-- @describe scalar ParserProofs.Runtime.VirtualFunctionReference.run
def run (input : Input) : Result :=
  ⟨plan {
    targetIsFunction := input.targetIsFunction
    hasSignature := input.hasSignature
    contextFree := input.contextFree
    hasNoExtensionReceiver := input.hasNoExtensionReceiver
    hasOwnerReceiverType := input.hasOwnerReceiverType
    ownerKind := input.ownerKind
    parameterCountMatches := input.parameterCountMatches
    ownerIsSyntheticOrImported := input.ownerIsSyntheticOrImported
    isAddMember := input.isAddMember
    hasSingleValueParameter := input.hasSingleValueParameter
    returnsBoolean := input.returnsBoolean
    runtimeBackedListMemberAvailable := input.runtimeBackedListMemberAvailable
    enumDispatchHelperAvailable := input.enumDispatchHelperAvailable
    virtualDispatchAvailable := input.virtualDispatchAvailable
  }⟩

end ParserProofs.Runtime.VirtualFunctionReference
end
