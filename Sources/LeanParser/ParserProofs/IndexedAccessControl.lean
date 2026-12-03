set_option warningAsError true

namespace ParserProofs.IndexedAccessControl

inductive Stage where
  | start | afterExpression | afterComma | finish | done
  deriving DecidableEq

inductive Action where
  | invalid | parseExpression | consumeComma | finish | accept | reject
  deriving DecidableEq

structure Facts where
  atClose : Bool
  atComma : Bool
  parseSucceeded : Bool
  hasIndices : Bool

def step (stage : Stage) (facts : Facts) : Action × Stage :=
  match stage with
  | .start =>
    if facts.atClose then (.finish, .finish) else (.parseExpression, .afterExpression)
  | .afterExpression =>
    if !facts.parseSucceeded then (.finish, .finish)
    else if facts.atComma then (.consumeComma, .afterComma)
    else (.finish, .finish)
  | .afterComma => (.parseExpression, .afterExpression)
  | .finish =>
    if facts.hasIndices then (.accept, .done) else (.reject, .done)
  | .done => (.invalid, .done)

theorem startConsumesCloseBeforeRejectingEmptyAccess (facts : Facts) (closed : facts.atClose = true) :
    step .start facts = (.finish, .finish) := by
  simp [step, closed]

theorem startParsesNonEmptyAccess (facts : Facts) (notClosed : facts.atClose = false) :
    step .start facts = (.parseExpression, .afterExpression) := by
  simp [step, notClosed]

theorem commaContinuesAfterSuccessfulExpression (facts : Facts)
    (parsed : facts.parseSucceeded = true) (comma : facts.atComma = true) :
    step .afterExpression facts = (.consumeComma, .afterComma) := by
  simp [step, parsed, comma]

theorem missingExpressionFinishesAtCurrentPosition (facts : Facts)
    (failed : facts.parseSucceeded = false) :
    step .afterExpression facts = (.finish, .finish) := by
  simp [step, failed]

theorem closeWithoutCommaFinishes (facts : Facts)
    (parsed : facts.parseSucceeded = true) (noComma : facts.atComma = false) :
    step .afterExpression facts = (.finish, .finish) := by
  simp [step, parsed, noComma]

theorem afterCommaAlwaysAttemptsAnotherExpression (facts : Facts) :
    step .afterComma facts = (.parseExpression, .afterExpression) := rfl

theorem finalAcceptanceRequiresAnIndex (facts : Facts) :
    step .finish facts = (if facts.hasIndices then (.accept, .done) else (.reject, .done)) := by
  cases h : facts.hasIndices <;> simp [step, h]

end ParserProofs.IndexedAccessControl
