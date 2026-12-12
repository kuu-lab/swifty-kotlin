/- Record-shaped JVM coroutine member decision for the generated word binding. -/
import ParserProofs.JVMCoroutineMemberPlan

namespace ParserProofs.Runtime.JVMCoroutineMemberPlan

open ParserProofs.JVMCoroutineMemberPlan

structure Input where
  memberName : ByteArray
  argumentCount : Nat
  hasSuspendFunctionType : Bool
  suspendFunctionHasReceiver : Bool
  createCoroutineCalleeValid : Bool
  isContinuationReceiver : Bool
  isResultReceiver : Bool

structure Result where
  lowering : UInt8
  evaluateReceiver : Bool
  argumentEvaluation : UInt8

-- @describe word
def run (input : Input) : Result :=
  let decision := ParserProofs.JVMCoroutineMemberPlan.decide {
    member := decodeMemberName input.memberName.toList
    argumentCount := input.argumentCount
    hasSuspendFunctionType := input.hasSuspendFunctionType
    suspendFunctionHasReceiver := input.suspendFunctionHasReceiver
    createCoroutineCalleeValid := input.createCoroutineCalleeValid
    isContinuationReceiver := input.isContinuationReceiver
    isResultReceiver := input.isResultReceiver
  }
  ⟨decision.lowering.tag, decision.evaluateReceiver, decision.argumentEvaluation.tag⟩

end ParserProofs.Runtime.JVMCoroutineMemberPlan
