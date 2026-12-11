import ParserProofs.DeflateHuffman

namespace ParserProofs.DeflateHuffmanDecode

inductive Result where
  | symbol (index width : Nat)
  | empty
  | noMatch (width : Nat)
  | truncated (width : Nat)
  deriving DecidableEq

private def inputBit (word width : Nat) : Nat :=
  if word.testBit width then 1 else 0

private def scanFrom (counts : Array Nat) (word available : Nat) :
    Nat → Nat → Nat → Nat → Nat → Result
  | 0, width, _, _, _ => .noMatch width
  | remaining + 1, width, first, offset, previousCode =>
    if width < available then
      let code := 2 * previousCode + inputBit word width
      let count := counts[width + 1]!
      if first ≤ code ∧ code < first + count then
        .symbol (offset + (code - first)) (width + 1)
      else
        scanFrom counts word available remaining (width + 1) (2 * (first + count))
          (offset + count) code
    else
      .truncated width

def scan (counts : Array Nat) (word available : Nat) (maxLength : Nat) : Result :=
  match maxLength with
  | 0 => .empty
  | remaining + 1 => scanFrom counts word available (remaining + 1) 0 0 0 0

private def earlierCounts (counts : Array Nat) (width : Nat) : List Nat :=
  (List.range width).map fun i => counts[i + 1]!

private theorem earlierCounts_succ (counts : Array Nat) (width : Nat) :
    earlierCounts counts (width + 1) = earlierCounts counts width ++ [counts[width + 1]!] := by
  simp [earlierCounts, List.range_succ]

def firstCode (counts : Array Nat) (width : Nat) : Nat :=
  2 * DeflateHuffman.endAt (earlierCounts counts width) 0

def symbolOffset (counts : Array Nat) (width : Nat) : Nat :=
  (earlierCounts counts width).foldl (· + ·) 0

def prefixCode (word : Nat) : Nat → Nat
  | 0 => 0
  | width + 1 => 2 * prefixCode word width + inputBit word width

def inRange (counts : Array Nat) (word width : Nat) : Prop :=
  firstCode counts width ≤ prefixCode word (width + 1) ∧
    prefixCode word (width + 1) < firstCode counts width + counts[width + 1]!

inductive CanonicalScan (counts : Array Nat) (word available : Nat) : Nat → Nat → Result → Prop
  | noMatch : CanonicalScan counts word available 0 width (.noMatch width)
  | truncated (atEnd : available ≤ width) :
      CanonicalScan counts word available (remaining + 1) width (.truncated width)
  | symbol (hasBit : width < available) (inInterval : inRange counts word width) :
      CanonicalScan counts word available (remaining + 1) width
        (.symbol (symbolOffset counts width + (prefixCode word (width + 1) - firstCode counts width))
          (width + 1))
  | next (hasBit : width < available) (miss : ¬ inRange counts word width)
      (tail : CanonicalScan counts word available remaining (width + 1) result) :
      CanonicalScan counts word available (remaining + 1) width result

private theorem scanFrom_canonical (counts : Array Nat) (word available remaining width : Nat) :
    CanonicalScan counts word available remaining width
      (scanFrom counts word available remaining width (firstCode counts width)
        (symbolOffset counts width) (prefixCode word width)) := by
  induction remaining generalizing width with
  | zero => exact .noMatch
  | succ remaining ih =>
    rw [scanFrom]
    by_cases hasBit : width < available
    · rw [ite_eq_left hasBit]
      by_cases inInterval : inRange counts word width
      · rw [ite_eq_left (by simpa only [inRange, prefixCode] using inInterval)]
        exact .symbol hasBit inInterval
      · rw [ite_eq_right (by simpa only [inRange, prefixCode] using inInterval)]
        apply CanonicalScan.next hasBit inInterval
        have firstNext : firstCode counts (width + 1) =
            2 * (firstCode counts width + counts[width + 1]!) := by
          simp [firstCode, earlierCounts_succ, DeflateHuffman.endAt, DeflateHuffman.nextEnd,
            List.foldl_append]
        have offsetNext : symbolOffset counts (width + 1) =
            symbolOffset counts width + counts[width + 1]! := by
          simp [symbolOffset, earlierCounts_succ, List.foldl_append]
        rw [← firstNext, ← offsetNext]
        exact ih (width + 1)
    · rw [ite_eq_right hasBit]
      exact .truncated (Nat.le_of_not_gt hasBit)

theorem scan_canonical (counts : Array Nat) (word available remaining : Nat) :
    CanonicalScan counts word available (remaining + 1) 0
      (scan counts word available (remaining + 1)) := by
  exact scanFrom_canonical counts word available (remaining + 1) 0

theorem canonical_noMatch_width {counts word available remaining start width}
    (h : CanonicalScan counts word available remaining start (.noMatch width))
    (startAvailable : start ≤ available) : width = start + remaining ∧ width ≤ available := by
  generalize eq : Result.noMatch width = result at h
  induction h with
  | noMatch => cases eq; simp_all
  | truncated => cases eq
  | symbol => cases eq
  | next hasBit _ _ ih =>
    obtain ⟨endWidth, enough⟩ := ih (by omega) eq
    exact ⟨by omega, enough⟩

theorem canonical_truncated_width {counts word available remaining start width}
    (h : CanonicalScan counts word available remaining start (.truncated width))
    (startAvailable : start ≤ available) : width = available ∧ width < start + remaining := by
  generalize eq : Result.truncated width = result at h
  induction h with
  | noMatch => cases eq
  | truncated atEnd => cases eq; omega
  | symbol => cases eq
  | next hasBit _ _ ih =>
    obtain ⟨endWidth, short⟩ := ih (by omega) eq
    exact ⟨endWidth, by omega⟩

theorem canonical_symbol_location {counts word available remaining start index width}
    (h : CanonicalScan counts word available remaining start (.symbol index width)) :
    ∃ current, start ≤ current ∧ current < start + remaining ∧ current < available ∧
      width = current + 1 ∧ inRange counts word current ∧
      index = symbolOffset counts current + (prefixCode word width - firstCode counts current) ∧
      (∀ earlier, start ≤ earlier → earlier < current → ¬ inRange counts word earlier) := by
  generalize eq : Result.symbol index width = result at h
  induction h with
  | noMatch => cases eq
  | truncated => cases eq
  | @symbol current remaining hasBit inInterval =>
    cases eq
    exact ⟨current, by omega, by omega, hasBit, rfl, inInterval, rfl, by omega⟩
  | @next thisWidth remaining result _ miss _ ih =>
    obtain ⟨current, lo, hi, hasBit, consumed, inInterval, slot, prior⟩ := ih eq
    refine ⟨current, by omega, by omega, hasBit, consumed, inInterval, slot, ?_⟩
    intro earlier lower upper
    by_cases equal : earlier = thisWidth
    · simpa [equal] using miss
    · exact prior earlier (by omega) upper

theorem canonical_symbol_index_bound {counts word width}
    (h : inRange counts word width) :
    symbolOffset counts width + (prefixCode word (width + 1) - firstCode counts width) <
      symbolOffset counts (width + 1) := by
  unfold inRange at h
  simp only [symbolOffset, earlierCounts_succ, List.foldl_append, List.foldl_cons, List.foldl_nil]
  omega

@[simp] theorem scan_empty (counts : Array Nat) (word available : Nat) :
    scan counts word available 0 = .empty := rfl

end ParserProofs.DeflateHuffmanDecode
