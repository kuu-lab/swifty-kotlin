import ParserProofs.LambdaBodyPlan

set_option warningAsError true

namespace ParserProofs.Runtime.LambdaBodyPlanFFI

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

def encodeProbe : ParserProofs.LambdaBodyPlan.Probe → UInt64
  | .localFun => 1 | .localDecl => 2 | .valVarRecovery => 3
  | .localAssign => 4 | .nominalDecl => 5 | .expression => 6

def encodeBool : Bool → UInt64
  | false => 0 | true => 1

def encodeAction : ParserProofs.LambdaBodyPlan.BlockAction → UInt64
  | .rejectWithoutRollback => 1
  | .rollbackAndReject => 2
  | .adoptExpression => 3
  | .adoptBlock => 4

/-- Input `[startsValVar]`; output `[count, probe, rollbackBefore,
    requiresDiagnosticsChanged, isPlainExpression, …]`. -/
def runStatementPlan (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount != 1 then return (18446744073709551615 : UInt64)
  let startsValVar := readInput context 0 != 0
  let steps := ParserProofs.LambdaBodyPlan.statementProbePlan startsValVar
  writeOutput context 0 (UInt64.ofNat steps.length)
  for index in List.range steps.length do
    let step := steps.getD index ⟨.expression, true, false, false, true⟩
    let base := 1 + index * 5
    writeOutput context (UInt64.ofNat base) (encodeProbe step.probe)
    writeOutput context (UInt64.ofNat (base + 1)) (encodeBool step.rollbackBeforeProbe)
    writeOutput context (UInt64.ofNat (base + 2)) (encodeBool step.requiresDiagnosticsChanged)
    writeOutput context (UInt64.ofNat (base + 3)) (encodeBool step.rejectOnFailure)
    writeOutput context (UInt64.ofNat (base + 4)) (encodeBool step.isPlainExpressionParse)
  return UInt64.ofNat (1 + steps.length * 5)

/-- Input `[rangeCount, statementCount, hasStatementOnly, firstRangeAtZero,
    firstPlainExpression]`; output `[action]`. -/
def runBlockAction (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount != 5 then return (18446744073709551615 : UInt64)
  let action := ParserProofs.LambdaBodyPlan.blockAction
    (readInput context 0).toNat (readInput context 1).toNat
    (readInput context 2 != 0) (readInput context 3 != 0) (readInput context 4 != 0)
  writeOutput context 0 (encodeAction action)
  return 1

@[export kswiftk_lean_lambda_body_statement_plan_compute]
def computeStatementPlan (context : USize) (inputCount : UInt64) : IO UInt64 :=
  runStatementPlan context inputCount

@[export kswiftk_lean_lambda_body_block_action_compute]
def computeBlockAction (context : USize) (inputCount : UInt64) : IO UInt64 :=
  runBlockAction context inputCount

end ParserProofs.Runtime.LambdaBodyPlanFFI
