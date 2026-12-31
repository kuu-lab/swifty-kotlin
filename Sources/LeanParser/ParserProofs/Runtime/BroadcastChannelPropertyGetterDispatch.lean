import ParserProofs.CoroutineCallLoweringPlans

namespace ParserProofs.Runtime.BroadcastChannelPropertyGetterDispatch

inductive GetterKind where
  | none
  | extensionGetter
  | syntheticGetter
  deriving DecidableEq

structure Result where
  getterKind : GetterKind
  getterSymbol : UInt64
  interfaceTypeID : UInt64
  methodSlot : UInt64

-- @describe word
def run (input : ParserProofs.BroadcastChannelPropertyGetterDispatch.Input) : Result :=
  match ParserProofs.BroadcastChannelPropertyGetterDispatch.plan input with
  | none => ⟨.none, 0, 0, 0⟩
  | some target =>
    ⟨if target.usesExtensionGetter then .extensionGetter else .syntheticGetter,
      target.getterSymbol,
      target.interfaceTypeID,
      target.methodSlot⟩

end ParserProofs.Runtime.BroadcastChannelPropertyGetterDispatch
