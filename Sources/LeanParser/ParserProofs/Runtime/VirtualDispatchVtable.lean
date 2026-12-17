import ParserProofs.VirtualDispatchToFunction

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

-- @describe scalar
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
