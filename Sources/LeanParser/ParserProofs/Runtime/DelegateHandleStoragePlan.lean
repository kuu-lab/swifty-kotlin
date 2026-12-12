import ParserProofs.DelegateHandleStoragePlan

namespace ParserProofs.Runtime.DelegateHandleStoragePlan

structure Input where
  ownerKind : Nat
  isObjectLiteralProperty : Bool
  hasFieldOffset : Bool
  hasDispatchReceiver : Bool
  hasImplicitReceiver : Bool
  hasEnumStorageName : Bool

structure Result where
  plan : Nat

-- @describe word
def run (input : Input) : Result :=
  ⟨ParserProofs.DelegateHandleStoragePlan.choose
    input.ownerKind input.isObjectLiteralProperty input.hasFieldOffset
    input.hasDispatchReceiver input.hasImplicitReceiver input.hasEnumStorageName⟩

end ParserProofs.Runtime.DelegateHandleStoragePlan
