/-
Record-shaped lambda body statement probe plan for the generated scan binding.
-/
import ParserProofs.LambdaBodyPlan

namespace ParserProofs.Runtime.LambdaBodyPlanStatement

structure Input where
  bytes : ByteArray

structure Result where
  output : Array UInt64

private def encodeProbe : ParserProofs.LambdaBodyPlan.Probe → UInt64
  | .localFun => 1 | .localDecl => 2 | .valVarRecovery => 3
  | .localAssign => 4 | .nominalDecl => 5 | .expression => 6

private def encodeBool : Bool → UInt64
  | true => 1 | false => 0

-- @describe word
def run (input : Input) : Result :=
  let first : UInt8 := (input.bytes[0]?).getD 0
  let startsValVar := first != 0
  let steps := ParserProofs.LambdaBodyPlan.statementProbePlan startsValVar
  let encoded := [UInt64.ofNat steps.length] ++ steps.flatMap fun step =>
    [encodeProbe step.probe, encodeBool step.rollbackBeforeProbe,
     encodeBool step.requiresDiagnosticsChanged, encodeBool step.rejectOnFailure,
     encodeBool step.isPlainExpressionParse]
  ⟨encoded.toArray⟩

end ParserProofs.Runtime.LambdaBodyPlanStatement
