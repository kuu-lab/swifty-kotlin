/- Record-shaped AndroidX activity `viewModels` lowering plan for the
   generated word binding. -/
import ParserProofs.AndroidXActivityViewModel

namespace ParserProofs.Runtime.AndroidXActivityViewModelCallPlan

open ParserProofs.AndroidXActivityViewModel

structure Input where
  hasProvidedValue : Bool
  hasReceiverExpression : Bool
  hasImplicitExtension : Bool
  hasReifiedType : Bool
  hasFactoryArgument : Bool

structure Result where
  apply : Bool
  error : CallError
  receiverSource : ReceiverSource
  copyProvidedFactory : Bool
  nullCheckFactory : Bool
  storeArgumentCount : UInt64
  lazyArgumentCount : UInt64
  receiverConversionFirst : Bool
  fallbackBeforeToken : Bool
  storeBeforeLazy : Bool

def encode (plan : CallPlan) : Result :=
  ⟨plan.error == .none,
   plan.error,
   plan.receiverSource,
   plan.copyProvidedFactory,
   plan.nullCheckFactory,
   UInt64.ofNat plan.storeArgumentCount,
   UInt64.ofNat plan.lazyArgumentCount,
   plan.receiverConversionFirst,
   plan.fallbackBeforeToken,
   plan.storeBeforeLazy⟩

-- @describe word
def run (input : Input) : Result :=
  encode (planCall {
    hasProvidedValue := input.hasProvidedValue
    hasReceiverExpression := input.hasReceiverExpression
    hasImplicitExtension := input.hasImplicitExtension
    hasReifiedType := input.hasReifiedType
    hasFactoryArgument := input.hasFactoryArgument
  })

end ParserProofs.Runtime.AndroidXActivityViewModelCallPlan
