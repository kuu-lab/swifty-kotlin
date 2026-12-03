import ParserProofs.LambdaBodyControl

namespace ParserProofs.Tests.LambdaBodyControl

open ParserProofs.LambdaBodyControl

private def noRecovery : StatementFacts :=
  { leadingValVar := false, recoveryNameAvailable := false, localDeclDiagnosticsChanged := false }

private def recovery : StatementFacts :=
  { leadingValVar := true, recoveryNameAvailable := true, localDeclDiagnosticsChanged := true }

-- The probe order is local function, local property, assignment, nominal declaration, expression.

example : statementStep .start false noRecovery = step .attemptLocalFun .localFunTried := by native_decide

example : statementStep .afterLocalFunRollback false noRecovery = step .attemptLocalDecl .localDeclTried := by native_decide

example : statementStep .afterLocalDeclRollback false noRecovery = step .attemptLocalAssign .localAssignTried := by native_decide

example : statementStep .afterLocalAssignRollback false noRecovery = step .attemptNominalDecl .nominalDeclTried := by native_decide

example : statementStep .afterNominalDeclRollback false noRecovery = step .attemptExpression .expressionTried := by native_decide

-- A failed ordinary probe rolls back before the next probe.

example : statementStep .localFunTried false noRecovery = step .rollback .afterLocalFunRollback := by native_decide

example : statementStep .localAssignTried false noRecovery = step .rollback .afterLocalAssignRollback := by native_decide

example : statementStep .nominalDeclTried false noRecovery = step .rollback .afterNominalDeclRollback := by native_decide

-- Successful probes are accepted without a rollback.

example : statementStep .localFunTried true noRecovery = step .acceptLocalFun .done := by native_decide

example : statementStep .localDeclTried true noRecovery = step .acceptLocalDecl .done := by native_decide

example : statementStep .expressionTried true noRecovery = step .acceptExpression .done := by native_decide

-- The val/var recovery is accepted without rolling back its diagnostics.

example : statementStep .localDeclTried false recovery = step .acceptValVarRecovery .done := by native_decide

-- The final expression failure intentionally keeps its diagnostics.

example : statementStep .expressionTried false noRecovery = step .fail .done := by native_decide

-- Body adoption decisions.

example : lambdaBodyPlan true false false false false = .rejectEmptyRanges := by native_decide

example : lambdaBodyPlan false true false false false = .rollbackAndRejectEmptyStatements := by native_decide

example : lambdaBodyPlan false false false true true = .reuseSingleExpression := by native_decide

example : lambdaBodyPlan false false false true false = .rollbackAndRejectSingleExpression := by native_decide

example : lambdaBodyPlan false false true true true = .emitBlock := by native_decide

example : lambdaBodyPlan false false false false true = .emitBlock := by native_decide

end ParserProofs.Tests.LambdaBodyControl
