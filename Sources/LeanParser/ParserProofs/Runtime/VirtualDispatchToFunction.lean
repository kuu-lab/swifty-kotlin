import ParserProofs.VirtualDispatchToFunction

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.VirtualDispatchItable

open VirtualDispatch

structure Input where
  receiverKind : UInt8
  layoutStatus : UInt8
  hasSubtypes : UInt8
  abstractMember : UInt8
  synthetic : UInt8
  hasInterfaceSlot : UInt8

structure Result where
  route : UInt8

def decodeReceiver : UInt8 → InterfaceReceiver
  | 1 => .nominalClass
  | 2 => .interfaceOrTypeParam
  | 3 => .matchingIntersection
  | _ => .unsupported

def decodeLayout (input : Input) : ReceiverLayout :=
  match input.layoutStatus with
  | 0 => .unqueried
  | 2 => .available (input.synthetic != 0) (input.hasInterfaceSlot != 0)
  | _ => .missing

-- @describe scalar ParserProofs.Runtime.VirtualDispatchItable.run
def run (input : Input) : Result :=
  match itableRoute (decodeReceiver input.receiverKind) {
    layout := decodeLayout input
    hasSubtypes := input.hasSubtypes != 0
    abstractMember := input.abstractMember != 0
  } with
  | .direct => ⟨0⟩
  | .registeredSlot => ⟨1⟩
  | .zeroSlot => ⟨2⟩
  | .dynamic => ⟨3⟩
  | .receiverLayout => ⟨4⟩

end ParserProofs.Runtime.VirtualDispatchItable
end

section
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

-- @describe scalar ParserProofs.Runtime.VirtualDispatchOwner.run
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
  targetIsFunction : UInt8
  hasSignature : UInt8
  contextFree : UInt8
  hasNoExtensionReceiver : UInt8
  hasOwnerReceiverType : UInt8
  ownerKind : UInt8
  parameterCountMatches : UInt8
  ownerIsSyntheticOrImported : UInt8
  isAddMember : UInt8
  hasSingleValueParameter : UInt8
  returnsBoolean : UInt8
  runtimeBackedListMemberAvailable : UInt8
  enumDispatchHelperAvailable : UInt8
  virtualDispatchAvailable : UInt8

structure Result where
  planCode : UInt8

def asBool (value : UInt8) : Bool :=
  value != 0

def decodeOwnerKind (value : UInt8) : OwnerKind :=
  if value == 1 then .classType
  else if value == 2 then .interfaceType
  else if value == 3 then .enumClass
  else if value == 4 then .other
  else .unavailable

def toFacts (input : Input) : Facts :=
  {
    targetIsFunction := asBool input.targetIsFunction
    hasSignature := asBool input.hasSignature
    contextFree := asBool input.contextFree
    hasNoExtensionReceiver := asBool input.hasNoExtensionReceiver
    hasOwnerReceiverType := asBool input.hasOwnerReceiverType
    ownerKind := decodeOwnerKind input.ownerKind
    parameterCountMatches := asBool input.parameterCountMatches
    ownerIsSyntheticOrImported := asBool input.ownerIsSyntheticOrImported
    isAddMember := asBool input.isAddMember
    hasSingleValueParameter := asBool input.hasSingleValueParameter
    returnsBoolean := asBool input.returnsBoolean
    runtimeBackedListMemberAvailable := asBool input.runtimeBackedListMemberAvailable
    enumDispatchHelperAvailable := asBool input.enumDispatchHelperAvailable
    virtualDispatchAvailable := asBool input.virtualDispatchAvailable
  }

def planCode : Plan → UInt8
  | .ineligible => 0
  | .runtimeBackedList => 1
  | .enumEntryDispatch => 2
  | .virtualDispatch => 3

-- @describe scalar ParserProofs.Runtime.VirtualFunctionReference.run
def run (input : Input) : Result :=
  ⟨planCode (plan (toFacts input))⟩

end ParserProofs.Runtime.VirtualFunctionReference
end
