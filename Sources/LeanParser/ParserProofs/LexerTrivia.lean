namespace LexerTrivia

inductive Kind where
  | stop | spaces | tabs | newline | shebang | lineComment | blockComment
  deriving DecidableEq

structure Scan where
  kind : Kind
  endOffset : Nat

@[inline] def classify (start : Nat) (first second : UInt8) : Kind :=
  if first == 0x20 then .spaces
  else if first == 0x09 then .tabs
  else if first == 0x0D || first == 0x0A then .newline
  else if first == 0x23 && start == 0 && second == 0x21 then .shebang
  else if first == 0x2F && second == 0x2F then .lineComment
  else if first == 0x2F && second == 0x2A then .blockComment
  else .stop

@[specialize] def scanRun (keep : Nat → Bool) (cursor : Nat) : Nat → Nat
  | 0 => cursor
  | fuel + 1 =>
    if keep cursor then scanRun keep (cursor + 1) fuel else cursor

-- An exhausted run ends at its bound. Otherwise it leaves the first rejected byte unconsumed.
theorem scanRun_spec (keep : Nat → Bool) (start fuel : Nat) :
    let endOffset := scanRun keep start fuel
    start ≤ endOffset ∧ endOffset ≤ start + fuel ∧
      (∀ i, start ≤ i → i < endOffset → keep i = true) ∧
      (endOffset < start + fuel → keep endOffset = false) := by
  induction fuel generalizing start with
  | zero =>
    simp [scanRun]
    intro i fromStart beforeEnd
    omega
  | succ fuel ih =>
    cases step : keep start with
    | false =>
      simp [scanRun, step]
      intro i fromStart beforeEnd
      omega
    | true =>
      obtain ⟨lower, upper, consumed, stop⟩ := ih (start + 1)
      rw [scanRun, ite_eq_left (by simp [step])]
      refine ⟨by omega, by omega, ?_, fun h => stop (by omega)⟩
      intro i fromStart beforeEnd
      rcases Nat.eq_or_lt_of_le fromStart with same | later
      · simpa [← same] using step
      · exact consumed i (by omega) beforeEnd

-- The FFI encodes the two fields directly, avoiding a heap allocation per piece.
@[inline] def scanWith (read : Nat → UInt8) (count start : Nat) (finish : Kind → Nat → α) : α :=
  if start < count then
    let first := read start
    let second := if start + 1 < count then read (start + 1) else 0
    let kind := classify start first second
    let endOffset := match kind with
      | .spaces | .tabs => scanRun (fun i => read i == first) (start + 1) (count - (start + 1))
      | .newline => if first == 0x0D && second == 0x0A then start + 2 else start + 1
      | .lineComment | .shebang =>
        scanRun (fun i => read i != 0x0A) (start + 2) (count - (start + 2))
      | .stop | .blockComment => start
    finish kind endOffset
  else finish .stop start

def scan (read : Nat → UInt8) (count start : Nat) : Scan :=
  scanWith read count start Scan.mk

theorem scan_crlf {read : Nat → UInt8} (next : start + 1 < count)
    (cr : read start = 0x0D) (lf : read (start + 1) = 0x0A) :
    scan read count start = ⟨.newline, start + 2⟩ := by
  simp [scan, scanWith, classify, ite_eq_left (show start < count by omega), next, cr, lf]

theorem scan_lf {read : Nat → UInt8} (inBounds : start < count)
    (lf : read start = 0x0A) : scan read count start = ⟨.newline, start + 1⟩ := by
  simp [scan, scanWith, classify, inBounds, lf]

theorem scan_lone_cr {read : Nat → UInt8} (inBounds : start < count)
    (cr : read start = 0x0D) (noLF : start + 1 < count → read (start + 1) ≠ 0x0A) :
    scan read count start = ⟨.newline, start + 1⟩ := by
  by_cases next : start + 1 < count
  · simp [scan, scanWith, classify, inBounds, cr, next, noLF next]
  · simp [scan, scanWith, classify, inBounds, cr, next]

theorem scan_shebang_iff {read : Nat → UInt8} :
    (scan read count start).kind = .shebang ↔
      start = 0 ∧ start + 1 < count ∧ read start = 0x23 ∧ read (start + 1) = 0x21 := by
  by_cases inBounds : start < count
  · by_cases next : start + 1 < count
    · by_cases hash : read start = 0x23
      · simp [scan, scanWith, inBounds, next, classify, hash]
      · simp [scan, scanWith, inBounds, next, classify, hash]
        split <;> (try split) <;> (try split) <;> (try split) <;> (try split) <;> simp
    · simp [scan, scanWith, inBounds, next, classify]
      split <;> (try split) <;> (try split) <;> simp
  · have noNext : ¬start + 1 < count := by omega
    simp [scan, scanWith, inBounds, noNext]

theorem scan_lineComment {read : Nat → UInt8} (next : start + 1 < count)
    (slash : read start = 0x2F) (secondSlash : read (start + 1) = 0x2F) :
    scan read count start =
      ⟨.lineComment, scanRun (fun i => read i != 0x0A) (start + 2) (count - (start + 2))⟩ := by
  simp [scan, scanWith, classify, ite_eq_left (show start < count by omega), next, slash, secondSlash]

theorem scan_blockComment {read : Nat → UInt8} (next : start + 1 < count)
    (slash : read start = 0x2F) (star : read (start + 1) = 0x2A) :
    scan read count start = ⟨.blockComment, start⟩ := by
  simp [scan, scanWith, classify, ite_eq_left (show start < count by omega), next, slash, star]

theorem scan_spaces {read : Nat → UInt8} (inBounds : start < count) (space : read start = 0x20) :
    scan read count start =
      ⟨.spaces, scanRun (fun i => read i == 0x20) (start + 1) (count - (start + 1))⟩ := by
  simp [scan, scanWith, classify, inBounds, space]

theorem scan_tabs {read : Nat → UInt8} (inBounds : start < count) (tab : read start = 0x09) :
    scan read count start =
      ⟨.tabs, scanRun (fun i => read i == 0x09) (start + 1) (count - (start + 1))⟩ := by
  simp [scan, scanWith, classify, inBounds, tab]

theorem scan_nontrivia {read : Nat → UInt8}
    (plain : read start ≠ 0x20 ∧ read start ≠ 0x09 ∧ read start ≠ 0x0D ∧ read start ≠ 0x0A)
    (noShebang : start = 0 → read start = 0x23 → start + 1 < count → read (start + 1) ≠ 0x21)
    (noComment : read start = 0x2F → start + 1 < count →
      read (start + 1) ≠ 0x2F ∧ read (start + 1) ≠ 0x2A) :
    scan read count start = ⟨.stop, start⟩ := by
  obtain ⟨space, tab, cr, lf⟩ := plain
  by_cases inBounds : start < count
  · by_cases next : start + 1 < count
    · have notShebang : ¬(read start = 0x23 ∧ start = 0 ∧ read (start + 1) = 0x21) :=
        fun ⟨hash, zero, bang⟩ => noShebang zero hash next bang
      have notLine : ¬(read start = 0x2F ∧ read (start + 1) = 0x2F) :=
        fun ⟨slash, secondSlash⟩ => (noComment slash next).1 secondSlash
      have notBlock : ¬(read start = 0x2F ∧ read (start + 1) = 0x2A) :=
        fun ⟨slash, star⟩ => (noComment slash next).2 star
      have kindEq : classify start (read start) (read (start + 1)) = .stop := by
        unfold classify
        simp only [beq_iff_eq, Bool.and_eq_true, Bool.or_eq_true, and_assoc]
        simp only [ite_eq_right space, ite_eq_right tab, ite_eq_right (not_or.mpr ⟨cr, lf⟩),
          ite_eq_right notShebang, ite_eq_right notLine, ite_eq_right notBlock]
      simp [scan, scanWith, inBounds, next, kindEq]
    · simp [scan, scanWith, classify, inBounds, next, space, tab, cr, lf]
  · simp [scan, scanWith, inBounds]

theorem scan_comment_leaves_first_lf {read : Nat → UInt8} (next : start + 1 < count)
    (comment : (scan read count start).kind = .lineComment ∨
      (scan read count start).kind = .shebang) :
    let endOffset := (scan read count start).endOffset
    start + 2 ≤ endOffset ∧ endOffset ≤ count ∧
      (∀ i, start + 2 ≤ i → i < endOffset → read i ≠ 0x0A) ∧
      (endOffset < count → scan read count endOffset = ⟨.newline, endOffset + 1⟩) := by
  have spec := scanRun_spec (fun i => read i != 0x0A) (start + 2) (count - (start + 2))
  have inBounds : start < count := by omega
  have bound : start + 2 + (count - (start + 2)) = count := by omega
  have endEq : (scan read count start).endOffset =
      scanRun (fun i => read i != 0x0A) (start + 2) (count - (start + 2)) := by
    simp only [scan, scanWith, inBounds, next, ite_true] at comment ⊢
    rcases comment with comment | comment <;> simp [comment]
  dsimp only
  rw [endEq]
  obtain ⟨lower, upper, consumed, stop⟩ := spec
  rw [bound] at upper stop
  refine ⟨lower, upper, ?_, ?_⟩
  · intro i fromStart beforeEnd
    simpa using consumed i fromStart beforeEnd
  · intro beforeEnd
    exact scan_lf beforeEnd (by simpa using stop beforeEnd)

end LexerTrivia
