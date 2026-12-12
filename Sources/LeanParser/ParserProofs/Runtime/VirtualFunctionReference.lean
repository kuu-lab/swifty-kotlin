import ParserProofs.VirtualFunctionReference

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

-- @describe scalar
def run (input : Input) : Result :=
  ⟨planCode (plan (toFacts input))⟩

end ParserProofs.Runtime.VirtualFunctionReference
