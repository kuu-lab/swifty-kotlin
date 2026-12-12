import ParserProofs.BroadcastChannelPropertyGetterDispatch

namespace ParserProofs.Runtime.BroadcastChannelPropertyGetterDispatch

structure Input where
  receiverSymbol : UInt64
  broadcastChannelSymbol : UInt64
  ownerKind : UInt64
  propertyKind : UInt64
  calleeKind : UInt64
  propertyRuntimeBridge : UInt64
  accessorRuntimeBridge : UInt64
  getterSlot : UInt64
  hasExtensionGetter : UInt64
  extensionGetterSymbol : UInt64
  syntheticGetterSymbol : UInt64
  interfaceTypeID : UInt64

structure Result where
  getterKind : UInt64
  getterSymbol : UInt64
  interfaceTypeID : UInt64
  methodSlot : UInt64

private def missing : UInt64 := 18446744073709551615

private def optionalWord (word : UInt64) : Option UInt64 :=
  if word == missing then none else some word

private def decodeOwnerKind (tag : UInt64) : ParserProofs.BroadcastChannelPropertyGetterDispatch.OwnerKind :=
  if tag == 1 then .interface else .other

private def decodePropertyKind (tag : UInt64) : ParserProofs.BroadcastChannelPropertyGetterDispatch.PropertyKind :=
  if tag == 1 then .property else .other

private def decodeCalleeKind (tag : UInt64) : ParserProofs.BroadcastChannelPropertyGetterDispatch.CalleeKind :=
  match tag with
  | 1 => .property
  | 2 => .getterAccessor
  | 3 => .setterAccessor
  | _ => .other

-- @describe word
def run (input : Input) : Result :=
  let semanticInput : ParserProofs.BroadcastChannelPropertyGetterDispatch.Input := {
    receiverSymbol := optionalWord input.receiverSymbol
    broadcastChannelSymbol := optionalWord input.broadcastChannelSymbol
    ownerKind := decodeOwnerKind input.ownerKind
    propertyKind := decodePropertyKind input.propertyKind
    calleeKind := decodeCalleeKind input.calleeKind
    propertyRuntimeBridge := input.propertyRuntimeBridge == 1
    accessorRuntimeBridge := input.accessorRuntimeBridge == 1
    getterSlot := optionalWord input.getterSlot
    extensionGetterSymbol := if input.hasExtensionGetter == 1 then some input.extensionGetterSymbol else none
    syntheticGetterSymbol := input.syntheticGetterSymbol
    interfaceTypeID := input.interfaceTypeID
  }
  match ParserProofs.BroadcastChannelPropertyGetterDispatch.plan semanticInput with
  | none => ⟨0, 0, 0, 0⟩
  | some target =>
    ⟨if target.usesExtensionGetter then 1 else 2,
      target.getterSymbol,
      target.interfaceTypeID,
      target.methodSlot⟩

end ParserProofs.Runtime.BroadcastChannelPropertyGetterDispatch
