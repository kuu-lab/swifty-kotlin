namespace BacktickedIdentifier

structure ScanResult where
  endOffset : Nat
  needsDiagnostic : Bool

@[inline] def delimiter : UInt8 := 0x60

/-- Scan after the opening backtick. The end offset is exclusive. -/
@[specialize] def scan (readByte : Nat → UInt8) (position : Nat) : Nat → ScanResult
  | 0 => ⟨position, true⟩
  | remaining + 1 =>
    if readByte position = delimiter then ⟨position + 1, false⟩
    else scan readByte (position + 1) remaining

theorem scanStopsAtFirstDelimiterOrDiagnosesAtEOF
    (readByte : Nat → UInt8) (position remaining : Nat) :
    let result := scan readByte position remaining
    if result.needsDiagnostic then
      result.endOffset = position + remaining ∧
        ∀ i, position ≤ i → i < result.endOffset → readByte i ≠ delimiter
    else
      position < result.endOffset ∧ result.endOffset ≤ position + remaining ∧
        readByte (result.endOffset - 1) = delimiter ∧
        ∀ i, position ≤ i → i < result.endOffset - 1 → readByte i ≠ delimiter := by
  induction remaining generalizing position with
  | zero =>
    simp [scan]
    omega
  | succ remaining ih =>
    by_cases closes : readByte position = delimiter
    · simp [scan, closes]
      omega
    · simp only [scan, if_neg closes]
      specialize ih (position + 1)
      by_cases diagnose : (scan readByte (position + 1) remaining).needsDiagnostic = true
      · simp only [diagnose, if_true] at ih ⊢
        refine ⟨by omega, ?_⟩
        intro i start before
        rcases Nat.eq_or_lt_of_le start with rfl | later
        · exact closes
        · exact ih.2 i (by omega) before
      · simp only [diagnose, if_false] at ih ⊢
        obtain ⟨afterStart, inBounds, delimiterAtEnd, beforeDelimiter⟩ := ih
        refine ⟨by omega, by omega, delimiterAtEnd, ?_⟩
        intro i start before
        rcases Nat.eq_or_lt_of_le start with rfl | later
        · exact closes
        · exact beforeDelimiter i (by omega) before

end BacktickedIdentifier
