/- Record-shaped AndroidX Context service lowering plan for the generated
   word binding. -/
import ParserProofs.AndroidXActivityToContext

namespace ParserProofs.Runtime.AndroidXContextServiceCallPlan

open ParserProofs.AndroidXContextService

structure Input where
  hasProvidedValue : UInt8
  hasReceiverExpression : UInt8
  hasImplicitExtension : UInt8
  hasReifiedType : UInt8

structure Result where
  apply : UInt8
  error : UInt64
  receiverSource : UInt64
  argumentCount : UInt64
  receiverFirst : UInt8
  classTokenSecond : UInt8
  usesExpressionType : UInt8

def errorTag : CallError → UInt64
  | .none => 0
  | .missingReceiver => 1
  | .missingReifiedType => 2

def receiverTag : ReceiverSource → UInt64
  | .none => 0
  | .providedValue => 1
  | .expression => 2
  | .implicitExtension => 3

def encode (plan : CallPlan) : Result :=
  ⟨if plan.error == .none then 1 else 0,
   errorTag plan.error,
   receiverTag plan.receiverSource,
   UInt64.ofNat plan.argumentCount,
   if plan.receiverFirst then 1 else 0,
   if plan.classTokenSecond then 1 else 0,
   if plan.usesExpressionType then 1 else 0⟩

-- @describe word
def run (input : Input) : Result :=
  encode (planCall {
    hasProvidedValue := input.hasProvidedValue != 0
    hasReceiverExpression := input.hasReceiverExpression != 0
    hasImplicitExtension := input.hasImplicitExtension != 0
    hasReifiedType := input.hasReifiedType != 0
  })

end ParserProofs.Runtime.AndroidXContextServiceCallPlan
