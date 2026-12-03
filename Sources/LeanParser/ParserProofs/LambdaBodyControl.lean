set_option warningAsError true

namespace ParserProofs.LambdaBodyControl

inductive StatementStage where
  | start
  | localFunTried
  | afterLocalFunRollback
  | localDeclTried
  | localDeclRollbackToFail
  | afterLocalDeclRollback
  | localAssignTried
  | afterLocalAssignRollback
  | nominalDeclTried
  | afterNominalDeclRollback
  | expressionTried
  | done
  deriving DecidableEq

inductive StatementAction where
  | invalid
  | attemptLocalFun
  | rollback
  | acceptLocalFun
  | attemptLocalDecl
  | acceptLocalDecl
  | acceptValVarRecovery
  | fail
  | attemptLocalAssign
  | acceptLocalAssign
  | attemptNominalDecl
  | acceptNominalDecl
  | attemptExpression
  | acceptExpression
  deriving DecidableEq

structure StatementStep where
  action : StatementAction
  next : StatementStage
  deriving DecidableEq

structure StatementFacts where
  leadingValVar : Bool
  recoveryNameAvailable : Bool
  localDeclDiagnosticsChanged : Bool

def step (action : StatementAction) (next : StatementStage) : StatementStep :=
  { action, next }

def statementStep (stage : StatementStage) (attemptSucceeded : Bool)
    (facts : StatementFacts) : StatementStep :=
  match stage with
  | .start => step .attemptLocalFun .localFunTried
  | .localFunTried =>
    if attemptSucceeded then step .acceptLocalFun .done
    else step .rollback .afterLocalFunRollback
  | .afterLocalFunRollback => step .attemptLocalDecl .localDeclTried
  | .localDeclTried =>
    if attemptSucceeded then step .acceptLocalDecl .done
    else if facts.leadingValVar && facts.localDeclDiagnosticsChanged then
      if facts.recoveryNameAvailable then step .acceptValVarRecovery .done
      else step .rollback .localDeclRollbackToFail
    else step .rollback .afterLocalDeclRollback
  | .localDeclRollbackToFail => step .fail .done
  | .afterLocalDeclRollback => step .attemptLocalAssign .localAssignTried
  | .localAssignTried =>
    if attemptSucceeded then step .acceptLocalAssign .done
    else step .rollback .afterLocalAssignRollback
  | .afterLocalAssignRollback => step .attemptNominalDecl .nominalDeclTried
  | .nominalDeclTried =>
    if attemptSucceeded then step .acceptNominalDecl .done
    else step .rollback .afterNominalDeclRollback
  | .afterNominalDeclRollback => step .attemptExpression .expressionTried
  | .expressionTried =>
    if attemptSucceeded then step .acceptExpression .done
    else step .fail .done
  | .done => step .invalid .done

def statementStageCode : StatementStage → Nat
  | .start => 0
  | .localFunTried => 1
  | .afterLocalFunRollback => 2
  | .localDeclTried => 3
  | .localDeclRollbackToFail => 4
  | .afterLocalDeclRollback => 5
  | .localAssignTried => 6
  | .afterLocalAssignRollback => 7
  | .nominalDeclTried => 8
  | .afterNominalDeclRollback => 9
  | .expressionTried => 10
  | .done => 11

def statementStageFromCode : Nat → Option StatementStage
  | 0 => some .start
  | 1 => some .localFunTried
  | 2 => some .afterLocalFunRollback
  | 3 => some .localDeclTried
  | 4 => some .localDeclRollbackToFail
  | 5 => some .afterLocalDeclRollback
  | 6 => some .localAssignTried
  | 7 => some .afterLocalAssignRollback
  | 8 => some .nominalDeclTried
  | 9 => some .afterNominalDeclRollback
  | 10 => some .expressionTried
  | 11 => some .done
  | _ => none

def statementActionCode : StatementAction → Nat
  | .invalid => 0
  | .attemptLocalFun => 1
  | .rollback => 2
  | .acceptLocalFun => 3
  | .attemptLocalDecl => 4
  | .acceptLocalDecl => 5
  | .acceptValVarRecovery => 6
  | .fail => 7
  | .attemptLocalAssign => 8
  | .acceptLocalAssign => 9
  | .attemptNominalDecl => 10
  | .acceptNominalDecl => 11
  | .attemptExpression => 12
  | .acceptExpression => 13

def encodeStatementStep (result : StatementStep) : Nat :=
  statementActionCode result.action + 256 * statementStageCode result.next

theorem statementStageRoundTrip (stage : StatementStage) :
    statementStageFromCode (statementStageCode stage) = some stage := by
  cases stage <;> rfl

theorem startsWithLocalFun (facts : StatementFacts) :
    statementStep .start false facts = step .attemptLocalFun .localFunTried := rfl

theorem localFunSuccessIsAccepted (facts : StatementFacts) :
    statementStep .localFunTried true facts = step .acceptLocalFun .done := rfl

theorem localFunFailureRollsBackBeforeLocalDecl (facts : StatementFacts) :
    statementStep .localFunTried false facts = step .rollback .afterLocalFunRollback ∧
      statementStep .afterLocalFunRollback false facts = step .attemptLocalDecl .localDeclTried := by
  exact ⟨rfl, rfl⟩

theorem localDeclSuccessIsAccepted (facts : StatementFacts) :
    statementStep .localDeclTried true facts = step .acceptLocalDecl .done := rfl

theorem valVarRecoveryIsAcceptedWithoutRollback :
    statementStep .localDeclTried false
      { leadingValVar := true, recoveryNameAvailable := true, localDeclDiagnosticsChanged := true } =
      step .acceptValVarRecovery .done := rfl

theorem valVarRecoveryFailureRollsBackThenFails :
    statementStep .localDeclTried false
      { leadingValVar := true, recoveryNameAvailable := false, localDeclDiagnosticsChanged := true } =
      step .rollback .localDeclRollbackToFail ∧
    statementStep .localDeclRollbackToFail false
      { leadingValVar := true, recoveryNameAvailable := false, localDeclDiagnosticsChanged := true } =
      step .fail .done := by
  exact ⟨rfl, rfl⟩

theorem localDeclFailureWithoutRecoveryContinuesAfterRollback
    (leadingValVar recoveryNameAvailable : Bool) :
    statementStep .localDeclTried false
      { leadingValVar, recoveryNameAvailable, localDeclDiagnosticsChanged := false } =
      step .rollback .afterLocalDeclRollback ∧
    statementStep .afterLocalDeclRollback false
      { leadingValVar, recoveryNameAvailable, localDeclDiagnosticsChanged := false } =
      step .attemptLocalAssign .localAssignTried := by
  cases leadingValVar <;> exact ⟨rfl, rfl⟩

theorem localAssignSuccessIsAccepted (facts : StatementFacts) :
    statementStep .localAssignTried true facts = step .acceptLocalAssign .done := rfl

theorem localAssignFailureRollsBackBeforeNominalDecl (facts : StatementFacts) :
    statementStep .localAssignTried false facts = step .rollback .afterLocalAssignRollback ∧
      statementStep .afterLocalAssignRollback false facts = step .attemptNominalDecl .nominalDeclTried := by
  exact ⟨rfl, rfl⟩

theorem nominalDeclSuccessIsAccepted (facts : StatementFacts) :
    statementStep .nominalDeclTried true facts = step .acceptNominalDecl .done := rfl

theorem nominalDeclFailureRollsBackBeforeExpression (facts : StatementFacts) :
    statementStep .nominalDeclTried false facts = step .rollback .afterNominalDeclRollback ∧
      statementStep .afterNominalDeclRollback false facts = step .attemptExpression .expressionTried := by
  exact ⟨rfl, rfl⟩

theorem expressionSuccessIsAccepted (facts : StatementFacts) :
    statementStep .expressionTried true facts = step .acceptExpression .done := rfl

theorem expressionFailureFailsWithoutRollback (facts : StatementFacts) :
    statementStep .expressionTried false facts = step .fail .done := rfl

inductive BodyPlan where
  | rejectEmptyRanges
  | rollbackAndRejectEmptyStatements
  | reuseSingleExpression
  | rollbackAndRejectSingleExpression
  | emitBlock
  deriving DecidableEq

def lambdaBodyPlan (rangesEmpty statementsEmpty hasStatementOnlyBody singleRangeAtZero firstStatementPlain : Bool) : BodyPlan :=
  if rangesEmpty then .rejectEmptyRanges
  else if statementsEmpty then .rollbackAndRejectEmptyStatements
  else if singleRangeAtZero then
    if hasStatementOnlyBody then .emitBlock
    else if firstStatementPlain then .reuseSingleExpression
    else .rollbackAndRejectSingleExpression
  else .emitBlock

def bodyPlanCode : BodyPlan → Nat
  | .rejectEmptyRanges => 0
  | .rollbackAndRejectEmptyStatements => 1
  | .reuseSingleExpression => 2
  | .rollbackAndRejectSingleExpression => 3
  | .emitBlock => 4

theorem emptyRangesRejectWithoutRollback
    (statementsEmpty hasStatementOnlyBody singleRangeAtZero firstStatementPlain : Bool) :
    lambdaBodyPlan true statementsEmpty hasStatementOnlyBody singleRangeAtZero firstStatementPlain =
      .rejectEmptyRanges := rfl

theorem emptyStatementsRollbackAndReject
    (hasStatementOnlyBody singleRangeAtZero firstStatementPlain : Bool) :
    lambdaBodyPlan false true hasStatementOnlyBody singleRangeAtZero firstStatementPlain =
      .rollbackAndRejectEmptyStatements := rfl

theorem plainSingleExpressionIsReused (hasStatementOnlyBody : Bool) :
    hasStatementOnlyBody = false →
      lambdaBodyPlan false false hasStatementOnlyBody true true = .reuseSingleExpression := by
  intro h
  subst h
  rfl

theorem nonPlainSingleExpressionRollsBackAndRejects (hasStatementOnlyBody firstStatementPlain : Bool) :
    hasStatementOnlyBody = false → firstStatementPlain = false →
      lambdaBodyPlan false false hasStatementOnlyBody true firstStatementPlain =
        .rollbackAndRejectSingleExpression := by
  intro statementOnly plain
  subst statementOnly
  subst plain
  rfl

theorem statementOnlySingleRangeEmitsBlock (firstStatementPlain : Bool) :
    lambdaBodyPlan false false true true firstStatementPlain = .emitBlock := by
  cases firstStatementPlain <;> rfl

theorem multipleOrNestedRangesEmitBlock
    (hasStatementOnlyBody firstStatementPlain : Bool) :
    lambdaBodyPlan false false hasStatementOnlyBody false firstStatementPlain = .emitBlock := by
  cases hasStatementOnlyBody <;> cases firstStatementPlain <;> rfl

end ParserProofs.LambdaBodyControl
