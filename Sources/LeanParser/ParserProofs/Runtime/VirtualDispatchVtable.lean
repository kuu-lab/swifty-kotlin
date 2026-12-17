import ParserProofs.VirtualDispatchToFunction

namespace ParserProofs.Runtime.VirtualDispatchVtable

structure Input where
  extensionAccessor : Bool
  anyRuntimeBridge : Bool
  internalMember : Bool
  finalMember : Bool
  virtualMemberFlag : Bool
  ownerHasSubtypes : Bool
  ownerAbstract : Bool
  ownerOpen : Bool

structure Result where
  useVtable : Bool

-- @describe scalar
def run (input : Input) : Result :=
  ⟨VirtualDispatch.usesVtable {
      extensionAccessor := input.extensionAccessor
      anyRuntimeBridge := input.anyRuntimeBridge
      internalMember := input.internalMember
      finalMember := input.finalMember
      virtualMemberFlag := input.virtualMemberFlag
      ownerHasSubtypes := input.ownerHasSubtypes
      ownerAbstract := input.ownerAbstract
      ownerOpen := input.ownerOpen
    }⟩

end ParserProofs.Runtime.VirtualDispatchVtable
