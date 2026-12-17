import ParserProofs.VirtualDispatchToFunction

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

-- @describe scalar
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
