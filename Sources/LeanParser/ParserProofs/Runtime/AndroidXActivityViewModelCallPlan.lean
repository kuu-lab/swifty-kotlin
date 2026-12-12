/- Record-shaped AndroidX activity `viewModels` lowering plan for the
   generated word binding. -/
import ParserProofs.AndroidXActivityViewModel

namespace ParserProofs.Runtime.AndroidXActivityViewModelCallPlan

open ParserProofs.AndroidXActivityViewModel

structure Input where
  hasProvidedValue : UInt8
  hasReceiverExpression : UInt8
  hasImplicitExtension : UInt8
  hasReifiedType : UInt8
  hasFactoryArgument : UInt8

structure Result where
  apply : UInt8
  error : UInt64
  receiverSource : UInt64
  copyProvidedFactory : UInt8
  nullCheckFactory : UInt8
  storeArgumentCount : UInt64
  lazyArgumentCount : UInt64
  receiverConversionFirst : UInt8
  fallbackBeforeToken : UInt8
  storeBeforeLazy : UInt8

def errorTag : CallError → UInt64
  | .none => 0
  | .missingReceiverOrReifiedType => 1

def receiverTag : ReceiverSource → UInt64
  | .none => 0
  | .providedValue => 1
  | .expression => 2
  | .implicitExtension => 3

def encode (plan : CallPlan) : Result :=
  ⟨if plan.error == .none then 1 else 0,
   errorTag plan.error,
   receiverTag plan.receiverSource,
   if plan.copyProvidedFactory then 1 else 0,
   if plan.nullCheckFactory then 1 else 0,
   UInt64.ofNat plan.storeArgumentCount,
   UInt64.ofNat plan.lazyArgumentCount,
   if plan.receiverConversionFirst then 1 else 0,
   if plan.fallbackBeforeToken then 1 else 0,
   if plan.storeBeforeLazy then 1 else 0⟩

-- @describe word
def run (input : Input) : Result :=
  encode (planCall {
    hasProvidedValue := input.hasProvidedValue != 0
    hasReceiverExpression := input.hasReceiverExpression != 0
    hasImplicitExtension := input.hasImplicitExtension != 0
    hasReifiedType := input.hasReifiedType != 0
    hasFactoryArgument := input.hasFactoryArgument != 0
  })

end ParserProofs.Runtime.AndroidXActivityViewModelCallPlan
