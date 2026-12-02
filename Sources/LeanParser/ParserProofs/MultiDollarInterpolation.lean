set_option warningAsError true

namespace ParserProofs.MultiDollarInterpolation

inductive FollowingByte where
  | braced
  | backticked
  | identifierStart
  | other
  deriving DecidableEq, Repr

inductive InterpolationKind where
  | literal
  | expression
  | simpleName
  deriving DecidableEq, Repr

structure Decision where
  kind : InterpolationKind
  literalDollars : Nat
  templateStartOffset : Nat
  consumedLength : Nat
  deriving DecidableEq, Repr

def literalDecision (runLength : Nat) : Decision :=
  ⟨.literal, runLength, runLength, runLength⟩

def decideInterpolation (requiredWidth runLength : Nat) (following : FollowingByte) : Decision :=
  if 0 < requiredWidth ∧ requiredWidth ≤ runLength then
    let literalDollars := runLength - requiredWidth
    match following with
    | .braced => ⟨.expression, literalDollars, literalDollars, runLength + 1⟩
    | .backticked | .identifierStart => ⟨.simpleName, literalDollars, literalDollars, runLength⟩
    | .other => literalDecision runLength
  else
    literalDecision runLength

theorem underwidthRemainsLiteral (underwidth : runLength < requiredWidth) :
    decideInterpolation requiredWidth runLength following = literalDecision runLength := by
  have invalid : ¬ (0 < requiredWidth ∧ requiredWidth ≤ runLength) := by omega
  simp [decideInterpolation, invalid]

theorem bracedInterpolationStartsIffWidthIsSatisfied :
    (decideInterpolation requiredWidth runLength .braced).kind = .expression ↔
      0 < requiredWidth ∧ requiredWidth ≤ runLength := by
  by_cases valid : 0 < requiredWidth ∧ requiredWidth ≤ runLength
  · simp [decideInterpolation, literalDecision, valid]
  · simp [decideInterpolation, literalDecision, valid]

theorem simpleInterpolationStartsIffWidthIsSatisfied
    (following : FollowingByte) (isSimple : following = .backticked ∨ following = .identifierStart) :
    (decideInterpolation requiredWidth runLength following).kind = .simpleName ↔
      0 < requiredWidth ∧ requiredWidth ≤ runLength := by
  rcases isSimple with backticked | identifier
  · subst following
    by_cases valid : 0 < requiredWidth ∧ requiredWidth ≤ runLength
    · simp [decideInterpolation, literalDecision, valid]
    · simp [decideInterpolation, literalDecision, valid]
  · subst following
    by_cases valid : 0 < requiredWidth ∧ requiredWidth ≤ runLength
    · simp [decideInterpolation, literalDecision, valid]
    · simp [decideInterpolation, literalDecision, valid]

theorem interpolationPreservesExcessDollars
    (valid : 0 < requiredWidth ∧ requiredWidth ≤ runLength)
    (following : FollowingByte)
    (isInterpolation : following = .braced ∨ following = .backticked ∨ following = .identifierStart) :
    let result := decideInterpolation requiredWidth runLength following
    result.literalDollars = runLength - requiredWidth ∧
      result.templateStartOffset = runLength - requiredWidth := by
  rcases isInterpolation with braced | backticked | identifier
  · subst following
    simp [decideInterpolation, valid]
  · subst following
    simp [decideInterpolation, valid]
  · subst following
    simp [decideInterpolation, valid]

theorem bracedInterpolationConsumesRunAndBrace
    (valid : 0 < requiredWidth ∧ requiredWidth ≤ runLength) :
    (decideInterpolation requiredWidth runLength .braced).consumedLength = runLength + 1 := by
  simp [decideInterpolation, valid]

theorem bracedTokenRangeEndsAtConsumedEnd
    (valid : 0 < requiredWidth ∧ requiredWidth ≤ runLength) :
    let result := decideInterpolation requiredWidth runLength .braced
    result.templateStartOffset + requiredWidth + 1 = result.consumedLength := by
  simp [decideInterpolation, valid]

theorem simpleInterpolationConsumesDollarRun
    (valid : 0 < requiredWidth ∧ requiredWidth ≤ runLength)
    (following : FollowingByte)
    (isSimple : following = .backticked ∨ following = .identifierStart) :
    (decideInterpolation requiredWidth runLength following).consumedLength = runLength := by
  rcases isSimple with backticked | identifier
  · subst following
    simp [decideInterpolation, valid]
  · subst following
    simp [decideInterpolation, valid]

theorem simpleTokenRangeEndsAtConsumedEnd
    (valid : 0 < requiredWidth ∧ requiredWidth ≤ runLength)
    (following : FollowingByte)
    (isSimple : following = .backticked ∨ following = .identifierStart) :
    let result := decideInterpolation requiredWidth runLength following
    result.templateStartOffset + requiredWidth = result.consumedLength := by
  rcases isSimple with backticked | identifier
  · subst following
    simp [decideInterpolation, valid]
  · subst following
    simp [decideInterpolation, valid]

theorem nonStartingByteRemainsLiteral :
    decideInterpolation requiredWidth runLength .other = literalDecision runLength := by
  by_cases valid : 0 < requiredWidth ∧ requiredWidth ≤ runLength
  · simp [decideInterpolation, literalDecision, valid]
  · simp [decideInterpolation, literalDecision, valid]

theorem rejectedInterpolationConsumesOnlyDollarRun
    (invalid : ¬ (0 < requiredWidth ∧ requiredWidth ≤ runLength)) :
    (decideInterpolation requiredWidth runLength following).consumedLength = runLength := by
  simp [decideInterpolation, literalDecision, invalid]

end ParserProofs.MultiDollarInterpolation
