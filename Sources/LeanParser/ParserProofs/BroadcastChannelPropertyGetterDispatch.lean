namespace ParserProofs.BroadcastChannelPropertyGetterDispatch

inductive OwnerKind where
  | other
  | interface
  deriving BEq, DecidableEq, Repr

inductive PropertyKind where
  | other
  | property
  deriving BEq, DecidableEq, Repr

inductive CalleeKind where
  | other
  | property
  | getterAccessor
  | setterAccessor
  deriving BEq, DecidableEq, Repr

structure Input where
  receiverSymbol : Option UInt64
  broadcastChannelSymbol : Option UInt64
  ownerKind : OwnerKind
  propertyKind : PropertyKind
  calleeKind : CalleeKind
  propertyRuntimeBridge : Bool
  accessorRuntimeBridge : Bool
  getterSlot : Option UInt64
  extensionGetterSymbol : Option UInt64
  syntheticGetterSymbol : UInt64
  interfaceTypeID : UInt64
  deriving Repr

structure Target where
  getterSymbol : UInt64
  interfaceTypeID : UInt64
  methodSlot : UInt64
  usesExtensionGetter : Bool
  deriving BEq, DecidableEq, Repr

def calleeCanReadProperty : CalleeKind → Bool
  | .property | .getterAccessor => true
  | .setterAccessor | .other => false

def plan (input : Input) : Option Target :=
  if input.receiverSymbol.isSome
      && input.receiverSymbol == input.broadcastChannelSymbol
      && input.ownerKind == .interface
      && input.propertyKind == .property
      && calleeCanReadProperty input.calleeKind
      && (input.propertyRuntimeBridge || input.accessorRuntimeBridge) then
    match input.getterSlot with
    | none => none
    | some methodSlot =>
      match input.extensionGetterSymbol with
      | some getterSymbol => some {
          getterSymbol
          interfaceTypeID := input.interfaceTypeID
          methodSlot
          usesExtensionGetter := true
        }
      | none => some {
          getterSymbol := input.syntheticGetterSymbol
          interfaceTypeID := input.interfaceTypeID
          methodSlot
          usesExtensionGetter := false
        }
  else
    none

end ParserProofs.BroadcastChannelPropertyGetterDispatch
