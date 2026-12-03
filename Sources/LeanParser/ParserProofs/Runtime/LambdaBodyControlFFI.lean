import ParserProofs.LambdaBodyControl

set_option warningAsError true

namespace ParserProofs.Runtime.LambdaBodyControlFFI

open ParserProofs.LambdaBodyControl

@[export kswiftk_lean_lambda_body_statement_step]
def statementStepFFI (stage attemptSucceeded leadingValVar recoveryNameAvailable localDeclDiagnosticsChanged : UInt8) : UInt64 :=
  match statementStageFromCode stage.toNat with
  | none => 18446744073709551615
  | some stage =>
    let facts := {
      leadingValVar := leadingValVar != 0
      recoveryNameAvailable := recoveryNameAvailable != 0
      localDeclDiagnosticsChanged := localDeclDiagnosticsChanged != 0
    }
    UInt64.ofNat (encodeStatementStep (statementStep stage (attemptSucceeded != 0) facts))

@[export kswiftk_lean_lambda_body_plan]
def lambdaBodyPlanFFI (rangesEmpty statementsEmpty hasStatementOnlyBody singleRangeAtZero firstStatementPlain : UInt8) : UInt64 :=
  UInt64.ofNat (bodyPlanCode (lambdaBodyPlan
    (rangesEmpty != 0) (statementsEmpty != 0) (hasStatementOnlyBody != 0)
    (singleRangeAtZero != 0) (firstStatementPlain != 0)))

end ParserProofs.Runtime.LambdaBodyControlFFI
