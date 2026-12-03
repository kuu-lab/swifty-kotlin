-- KUU-4878: the suppression matching decision. A suppression entry applies to
-- a diagnostic only when the entry's range contains the diagnostic's range
-- within the same file and the severity constraint is satisfied; the proofs
-- pin that neither another file nor an out-of-range position nor a severity
-- mismatch can ever be suppressed.

namespace ParserProofs

/-- One suppression entry: file, offset range, and severity constraint
    (0 = unconstrained). -/
structure SuppressionEntry where
  file : Nat
  startOff : Nat
  endOff : Nat
  severityConstraint : Nat
  deriving DecidableEq

/-- The severity constraint: unconstrained entries match every severity,
    constrained entries match exactly one. -/
def severityMatches (constraint severity : Nat) : Bool :=
  constraint == 0 || constraint == severity

/-- Range containment within one file: the file must be the same and the
    diagnostic's offsets must lie inside the entry's range. -/
def rangeContains (entry : SuppressionEntry) (queryFile queryStart queryEnd : Nat) : Bool :=
  entry.file == queryFile && entry.startOff <= queryStart && queryEnd <= entry.endOff

/-- One entry matches a diagnostic when both the range containment and the
    severity constraint hold. -/
def entryMatches (entry : SuppressionEntry) (queryFile queryStart queryEnd querySeverity : Nat) : Bool :=
  rangeContains entry queryFile queryStart queryEnd && severityMatches entry.severityConstraint querySeverity

/-- The suppression decision: any entry matching the diagnostic suppresses it. -/
def suppressionApplies (entries : List SuppressionEntry) (queryFile queryStart queryEnd querySeverity : Nat) : Bool :=
  entries.any fun entry => entryMatches entry queryFile queryStart queryEnd querySeverity

/-- The position comparison is exact: matching containment is decided by
    positions alone, so the same positions in the same order always yield
    the same verdict. -/
theorem position_comparison_exact (entry : SuppressionEntry) (qf qs qe : Nat) :
    rangeContains entry qf qs qe = true
      ↔ entry.file = qf ∧ entry.startOff ≤ qs ∧ qe ≤ entry.endOff := by
  simp [rangeContains, Bool.and_eq_true, Nat.ble_eq, beq_iff_eq, and_assoc]

/-- A different file is never contained — suppressions cannot leak across
    files. -/
theorem cross_file_never_contained (entry : SuppressionEntry) (qf qs qe : Nat)
    (h : entry.file ≠ qf) :
    rangeContains entry qf qs qe = false := by
  simp [rangeContains, h]

/-- Out-of-range positions are never contained. -/
theorem outside_range_never_contained (entry : SuppressionEntry) (qf qs qe : Nat)
    (h : entry.startOff > qs ∨ qe > entry.endOff) :
    rangeContains entry qf qs qe = false := by
  simp only [rangeContains]
  cases h with
  | inl hlt =>
      have : ¬ entry.startOff ≤ qs := Nat.not_le_of_gt hlt
      simp [this]
  | inr hgt =>
      have : ¬ qe ≤ entry.endOff := Nat.not_le_of_gt hgt
      simp [this]

/-- A severity mismatch never satisfies a constrained entry. -/
theorem severity_mismatch_never_matches (constraint severity : Nat)
    (hc : constraint ≠ 0) (hm : constraint ≠ severity) :
    severityMatches constraint severity = false := by
  simp [severityMatches, hc, hm]

/-- An unconstrained entry matches every severity. -/
theorem unconstrained_matches_any (severity : Nat) :
    severityMatches 0 severity = true := by
  simp [severityMatches]

/-- No entries means no suppression. -/
theorem empty_never_suppresses (qf qs qe qsev : Nat) :
    suppressionApplies [] qf qs qe qsev = false := by
  simp [suppressionApplies]

/-- A matching entry in the list suppresses the diagnostic. -/
theorem matching_entry_suppresses (entries : List SuppressionEntry) (entry : SuppressionEntry)
    (qf qs qe qsev : Nat)
    (hmem : entry ∈ entries)
    (hmatch : entryMatches entry qf qs qe qsev = true) :
    suppressionApplies entries qf qs qe qsev = true := by
  simp only [suppressionApplies, List.any_eq_true]
  exact ⟨entry, hmem, hmatch⟩

/-- Entries confined to another file can never suppress: file isolation holds
    for the whole list, not just one entry. -/
theorem foreign_file_never_suppresses (entries : List SuppressionEntry)
    (qf qs qe qsev : Nat)
    (h : ∀ entry ∈ entries, entry.file ≠ qf) :
    suppressionApplies entries qf qs qe qsev = false := by
  simp only [suppressionApplies, List.any_eq_false]
  intro entry hmem
  have hfile := cross_file_never_contained entry qf qs qe (h entry hmem)
  simp [entryMatches, hfile]

end ParserProofs
