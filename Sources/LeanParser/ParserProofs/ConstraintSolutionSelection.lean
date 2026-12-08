import Init.Data.List.Lemmas

set_option warningAsError true

namespace ParserProofs.ConstraintSolutionSelection

abbrev TypeKey := UInt32
abbrev CandidateAt := Nat → TypeKey
abbrev IsSubtype := TypeKey → TypeKey → Bool

structure Row where
  explicit : Option TypeKey := none
  hasLower : Bool := false
  hasUpper : Bool := false
  deriving DecidableEq

inductive Decision where
  | selected (candidate : TypeKey)
  | conflictingBounds (lower upper : TypeKey)
  | candidateError (candidate : TypeKey)
  deriving DecidableEq

structure Step where
  row : Nat
  decision : Decision
  deriving DecidableEq

private def chooseBounds (errorType : TypeKey) (rowIndex : Nat) (row : Row)
    (lowerCandidate upperCandidate : CandidateAt) (isSubtype : IsSubtype) : Decision :=
  if row.hasLower then
    let lower := lowerCandidate rowIndex
    if row.hasUpper then
      let upper := upperCandidate rowIndex
      if isSubtype lower upper then
        if lower = errorType then .candidateError lower else .selected lower
      else
        .conflictingBounds lower upper
    else if lower = errorType then
      .candidateError lower
    else
      .selected lower
  else if row.hasUpper then
    let upper := upperCandidate rowIndex
    if upper = errorType then .candidateError upper else .selected upper
  else
    .selected errorType

def chooseRow (errorType : TypeKey) (rowIndex : Nat) (row : Row)
    (lowerCandidate upperCandidate : CandidateAt) (isSubtype : IsSubtype) : Decision :=
  match row.explicit with
  | some explicit =>
    if explicit = errorType then
      chooseBounds errorType rowIndex row lowerCandidate upperCandidate isSubtype
    else
      .selected explicit
  | none => chooseBounds errorType rowIndex row lowerCandidate upperCandidate isSubtype

def selectRows (errorType : TypeKey) (rows : List Row)
    (lowerCandidate upperCandidate : CandidateAt) (isSubtype : IsSubtype) : List Step :=
  go 0 rows
where
  go (rowIndex : Nat) : List Row → List Step
    | [] => []
    | row :: rest =>
      match chooseRow errorType rowIndex row lowerCandidate upperCandidate isSubtype with
      | .selected candidate =>
        { row := rowIndex, decision := .selected candidate } ::
          go (rowIndex + 1) rest
      | .conflictingBounds lower upper =>
        [{ row := rowIndex, decision := .conflictingBounds lower upper }]
      | .candidateError candidate =>
        [{ row := rowIndex, decision := .candidateError candidate }]

theorem explicitBindingWins (errorType explicit : TypeKey) (rowIndex : Nat)
    (row : Row) (lowerCandidate upperCandidate : CandidateAt) (isSubtype : IsSubtype)
    (notError : explicit ≠ errorType) :
    chooseRow errorType rowIndex { row with explicit := some explicit }
      lowerCandidate upperCandidate isSubtype = .selected explicit := by
  simp [chooseRow, notError]

theorem unconstrainedChoosesErrorType (errorType : TypeKey) (rowIndex : Nat)
    (lowerCandidate upperCandidate : CandidateAt) (isSubtype : IsSubtype) :
    chooseRow errorType rowIndex {} lowerCandidate upperCandidate isSubtype =
      .selected errorType := by
  simp [chooseRow, chooseBounds]

theorem lowerOnlyChoosesLUB (errorType candidate : TypeKey) (rowIndex : Nat)
    (upperCandidate : CandidateAt) (isSubtype : IsSubtype) (notError : candidate ≠ errorType) :
    chooseRow errorType rowIndex { hasLower := true } (fun _ => candidate)
      upperCandidate isSubtype = .selected candidate := by
  simp [chooseRow, chooseBounds, notError]

theorem upperOnlyChoosesGLB (errorType candidate : TypeKey) (rowIndex : Nat)
    (lowerCandidate : CandidateAt) (isSubtype : IsSubtype) (notError : candidate ≠ errorType) :
    chooseRow errorType rowIndex { hasUpper := true } lowerCandidate
      (fun _ => candidate) isSubtype = .selected candidate := by
  simp [chooseRow, chooseBounds, notError]

theorem compatibleBoundsChooseLowerLUB (errorType lower upper : TypeKey) (rowIndex : Nat)
    (isSubtype : IsSubtype) (compatible : isSubtype lower upper = true)
    (notError : lower ≠ errorType) :
    chooseRow errorType rowIndex { hasLower := true, hasUpper := true }
      (fun _ => lower) (fun _ => upper) isSubtype = .selected lower := by
  simp [chooseRow, chooseBounds, compatible, notError]

theorem conflictingBoundsFailBeforeCandidateError (errorType upper : TypeKey) (rowIndex : Nat)
    (isSubtype : IsSubtype) (conflict : isSubtype errorType upper = false) :
    chooseRow errorType rowIndex { hasLower := true, hasUpper := true }
      (fun _ => errorType) (fun _ => upper) isSubtype =
        .conflictingBounds errorType upper := by
  simp [chooseRow, chooseBounds, conflict]

theorem compatibleErrorCandidateFails (errorType upper : TypeKey) (rowIndex : Nat)
    (isSubtype : IsSubtype) (compatible : isSubtype errorType upper = true) :
    chooseRow errorType rowIndex { hasLower := true, hasUpper := true }
      (fun _ => errorType) (fun _ => upper) isSubtype = .candidateError errorType := by
  simp [chooseRow, chooseBounds, compatible]

theorem selectRowsStopsAtFirstFailure (errorType lower upper : TypeKey)
    (isSubtype : IsSubtype) (compatible : isSubtype lower upper = true)
    (conflict : isSubtype lower errorType = false) (notError : lower ≠ errorType) :
    selectRows errorType
      [{ hasLower := true, hasUpper := true },
       { hasLower := true, hasUpper := true },
       { hasLower := true }]
      (fun _ => lower)
      (fun row => if row = 0 then upper else errorType)
      isSubtype =
        [{ row := 0, decision := .selected lower },
         { row := 1, decision := .conflictingBounds lower errorType }] := by
  simp [selectRows, selectRows.go, chooseRow, chooseBounds, compatible, conflict, notError]

end ParserProofs.ConstraintSolutionSelection
