/- Record-shaped AndroidX Context service lowering plan for the generated
   word binding. -/
import ParserProofs.AndroidXContextService

namespace ParserProofs.Runtime.AndroidXContextServiceCallPlan

open ParserProofs.AndroidXContextService

structure Input where
  hasProvidedValue : Bool
  hasReceiverExpression : Bool
  hasImplicitExtension : Bool
  hasReifiedType : Bool

structure Result where
  apply : Bool
  error : CallError
  receiverSource : ReceiverSource
  argumentCount : UInt64
  receiverFirst : Bool
  classTokenSecond : Bool
  usesExpressionType : Bool

def encode (plan : CallPlan) : Result :=
  ⟨plan.error == .none,
   plan.error,
   plan.receiverSource,
   UInt64.ofNat plan.argumentCount,
   plan.receiverFirst,
   plan.classTokenSecond,
   plan.usesExpressionType⟩

-- @describe word
def run (input : Input) : Result :=
  encode (planCall {
    hasProvidedValue := input.hasProvidedValue
    hasReceiverExpression := input.hasReceiverExpression
    hasImplicitExtension := input.hasImplicitExtension
    hasReifiedType := input.hasReifiedType
  })

end ParserProofs.Runtime.AndroidXContextServiceCallPlan
