import ParserProofs.BroadcastChannelPropertyGetterDispatch

namespace ParserProofs.Runtime.BroadcastChannelPropertyGetterDispatch

inductive GetterKind where
  | none
  | extensionGetter
  | syntheticGetter
  deriving DecidableEq

structure Input where
  receiverSymbol : Option UInt64
  broadcastChannelSymbol : Option UInt64
  ownerKind : ParserProofs.BroadcastChannelPropertyGetterDispatch.OwnerKind
  propertyKind : ParserProofs.BroadcastChannelPropertyGetterDispatch.PropertyKind
  calleeKind : ParserProofs.BroadcastChannelPropertyGetterDispatch.CalleeKind
  propertyRuntimeBridge : Bool
  accessorRuntimeBridge : Bool
  getterSlot : Option UInt64
  extensionGetterSymbol : Option UInt64
  syntheticGetterSymbol : UInt64
  interfaceTypeID : UInt64

structure Result where
  getterKind : GetterKind
  getterSymbol : UInt64
  interfaceTypeID : UInt64
  methodSlot : UInt64

-- @describe word
def run (input : Input) : Result :=
  let semanticInput : ParserProofs.BroadcastChannelPropertyGetterDispatch.Input := {
    receiverSymbol := input.receiverSymbol
    broadcastChannelSymbol := input.broadcastChannelSymbol
    ownerKind := input.ownerKind
    propertyKind := input.propertyKind
    calleeKind := input.calleeKind
    propertyRuntimeBridge := input.propertyRuntimeBridge
    accessorRuntimeBridge := input.accessorRuntimeBridge
    getterSlot := input.getterSlot
    extensionGetterSymbol := input.extensionGetterSymbol
    syntheticGetterSymbol := input.syntheticGetterSymbol
    interfaceTypeID := input.interfaceTypeID
  }
  match ParserProofs.BroadcastChannelPropertyGetterDispatch.plan semanticInput with
  | none => ⟨.none, 0, 0, 0⟩
  | some target =>
    ⟨if target.usesExtensionGetter then .extensionGetter else .syntheticGetter,
      target.getterSymbol,
      target.interfaceTypeID,
      target.methodSlot⟩

end ParserProofs.Runtime.BroadcastChannelPropertyGetterDispatch
