set_option warningAsError true

namespace ParserProofs.LambdaBodyPlan

inductive Probe where
  | localFun | localDecl | valVarRecovery | localAssign | nominalDecl | expression
  deriving DecidableEq, Repr

structure ProbeStep where
  probe : Probe
  rollbackBeforeProbe : Bool
  requiresDiagnosticsChanged : Bool
  rejectOnFailure : Bool
  isPlainExpressionParse : Bool
  deriving DecidableEq, Repr

/-- The speculative statement probes in their legacy order. Rolling back before
    `localDecl` discards a failed `localFun`; deliberately not rolling back before
    `valVarRecovery` lets Swift inspect whether the failed declaration probe emitted
    diagnostics. Every later probe first restores that checkpoint. -/
def statementProbePlan (startsValVar : Bool) : List ProbeStep :=
  [⟨.localFun, false, false, false, false⟩,
   ⟨.localDecl, true, false, false, false⟩]
   ++ (if startsValVar then [⟨.valVarRecovery, false, true, true, false⟩] else [])
   ++ [⟨.localAssign, true, false, false, false⟩,
       ⟨.nominalDecl, true, false, false, false⟩,
       ⟨.expression, true, false, false, true⟩]

theorem statementProbePlan_valVar :
    statementProbePlan true =
      [⟨.localFun, false, false, false, false⟩, ⟨.localDecl, true, false, false, false⟩,
       ⟨.valVarRecovery, false, true, true, false⟩, ⟨.localAssign, true, false, false, false⟩,
       ⟨.nominalDecl, true, false, false, false⟩, ⟨.expression, true, false, false, true⟩] := rfl

theorem statementProbePlan_other :
    statementProbePlan false =
      [⟨.localFun, false, false, false, false⟩, ⟨.localDecl, true, false, false, false⟩,
       ⟨.localAssign, true, false, false, false⟩, ⟨.nominalDecl, true, false, false, false⟩,
       ⟨.expression, true, false, false, true⟩] := rfl

theorem statementProbePlan_final_is_plain_expression (startsValVar : Bool) :
    (statementProbePlan startsValVar).getLast? =
      some ⟨.expression, true, false, false, true⟩ := by
  cases startsValVar <;> rfl

inductive BlockAction where
  | rejectWithoutRollback | rollbackAndReject | adoptExpression | adoptBlock
  deriving DecidableEq, Repr

/-- Block-body adoption after Swift has run the statement probes. The single
    range fast path may reuse a plain expression parse; a non-plain or missing
    parse restores diagnostics and lets the expression fallback run. -/
def blockAction (rangeCount statementCount : Nat) (hasStatementOnlyBody firstRangeAtZero firstPlainExpression : Bool) :
    BlockAction :=
  if rangeCount == 0 then
    .rejectWithoutRollback
  else if statementCount == 0 then
    .rollbackAndReject
  else if rangeCount == 1 && !hasStatementOnlyBody && firstRangeAtZero then
    if firstPlainExpression then .adoptExpression else .rollbackAndReject
  else
    .adoptBlock

theorem empty_ranges_reject_without_rollback :
    blockAction 0 statements only firstZero plain = .rejectWithoutRollback := by
  simp [blockAction]

theorem empty_statements_rollback (firstZero plain : Bool) :
    blockAction (ranges + 1) 0 only firstZero plain = .rollbackAndReject := by
  simp [blockAction]

theorem plain_single_expression_is_adopted :
    blockAction 1 1 false true true = .adoptExpression := by
  simp [blockAction]

theorem non_plain_single_expression_rolls_back :
    blockAction 1 1 false true false = .rollbackAndReject := by
  simp [blockAction]

theorem multiple_ranges_adopt_block :
    blockAction 2 1 false true true = .adoptBlock := by
  simp [blockAction]

end ParserProofs.LambdaBodyPlan
