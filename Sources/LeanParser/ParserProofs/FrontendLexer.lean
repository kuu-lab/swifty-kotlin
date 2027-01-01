import Init

set_option warningAsError true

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
    · simp only [scan, ite_eq_right closes]
      specialize ih (position + 1)
      by_cases diagnose : (scan readByte (position + 1) remaining).needsDiagnostic = true
      · simp only [diagnose, ite_true] at ih ⊢
        refine ⟨by omega, ?_⟩
        intro i start before
        rcases Nat.eq_or_lt_of_le start with rfl | later
        · exact closes
        · exact ih.2 i (by omega) before
      · simp only [diagnose] at ih ⊢
        obtain ⟨afterStart, inBounds, delimiterAtEnd, beforeDelimiter⟩ := ih
        refine ⟨by omega, by omega, delimiterAtEnd, ?_⟩
        intro i start before
        rcases Nat.eq_or_lt_of_le start with rfl | later
        · exact closes
        · exact beforeDelimiter i (by omega) before

end BacktickedIdentifier

/-
  BlockCommentScan.lean — Lean model of nested block comment termination
  scanning (`consumeBlockCommentTrivia` in KotlinLexer.swift).

  The scan starts just after the opening `/*` with depth 1 and walks the byte
  list: nested `/*` increments the depth, `*/` decrements it, and the scan
  stops exactly after the first `*/` that brings the depth to zero.  If the
  input ends first the comment is unterminated and the scan consumes every
  byte.  Structurally recursive on the input list, so termination is trivial.

  Result: consumed byte count (relative to the scan start) and whether the
  comment was terminated.
-/

namespace ParserProofs

structure BCOutcome where
  terminated : Bool
  consumed : Nat
  deriving Repr, DecidableEq

/-- `bcScan depth input acc` — `acc` counts bytes consumed so far. -/
def bcScan : Nat → List UInt8 → Nat → BCOutcome
  | _, [], acc => ⟨false, acc⟩
  | depth, b1 :: b2 :: rest, acc =>
      if b1 == 0x2F && b2 == 0x2A then
        bcScan (depth + 1) rest (acc + 2)
      else if b1 == 0x2A && b2 == 0x2F then
        if depth == 1 then ⟨true, acc + 2⟩
        else bcScan (depth - 1) rest (acc + 2)
      else
        bcScan depth (b2 :: rest) (acc + 1)
  | depth, [_], acc =>
      bcScan depth [] (acc + 1)

/-- Entry point: scan a block comment body starting just after the opening
    `/*` (depth 1). -/
def bcScanBody (input : List UInt8) : BCOutcome :=
  bcScan 1 input 0

end ParserProofs

set_option warningAsError true

namespace ParserProofs.LexerEscapes

def simpleEscape : Nat → Option (Fin 65536)
  | 0x6E => some 10
  | 0x74 => some 9
  | 0x72 => some 13
  | 0x22 => some 34
  | 0x27 => some 39
  | 0x5C => some 92
  | 0x24 => some 36
  | 0x62 => some 8
  | _ => none

end ParserProofs.LexerEscapes

namespace LexerTrivia

inductive Kind where
  | stop | spaces | tabs | newline | shebang | lineComment | blockComment
  deriving DecidableEq

structure Scan where
  kind : Kind
  endOffset : Nat

@[inline] def classify (start : Nat) (first second : UInt8) : Kind :=
  if first == 0x20 || first == 0x0C then .spaces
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
        scanRun (fun i => read i != 0x0A && read i != 0x0D) (start + 2) (count - (start + 2))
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
      ⟨.lineComment, scanRun (fun i => read i != 0x0A && read i != 0x0D) (start + 2) (count - (start + 2))⟩ := by
  simp [scan, scanWith, classify, ite_eq_left (show start < count by omega), next, slash, secondSlash]

theorem scan_blockComment {read : Nat → UInt8} (next : start + 1 < count)
    (slash : read start = 0x2F) (star : read (start + 1) = 0x2A) :
    scan read count start = ⟨.blockComment, start⟩ := by
  simp [scan, scanWith, classify, ite_eq_left (show start < count by omega), next, slash, star]

theorem scan_spaces {read : Nat → UInt8} (inBounds : start < count) (space : read start = 0x20) :
    scan read count start =
      ⟨.spaces, scanRun (fun i => read i == 0x20) (start + 1) (count - (start + 1))⟩ := by
  simp [scan, scanWith, classify, inBounds, space]

theorem scan_formFeed {read : Nat → UInt8} (inBounds : start < count) (formFeed : read start = 0x0C) :
    scan read count start =
      ⟨.spaces, scanRun (fun i => read i == 0x0C) (start + 1) (count - (start + 1))⟩ := by
  simp [scan, scanWith, classify, inBounds, formFeed]

theorem scan_tabs {read : Nat → UInt8} (inBounds : start < count) (tab : read start = 0x09) :
    scan read count start =
      ⟨.tabs, scanRun (fun i => read i == 0x09) (start + 1) (count - (start + 1))⟩ := by
  simp [scan, scanWith, classify, inBounds, tab]

theorem scan_nontrivia {read : Nat → UInt8}
    (plain : read start ≠ 0x20 ∧ read start ≠ 0x0C ∧ read start ≠ 0x09 ∧ read start ≠ 0x0D ∧ read start ≠ 0x0A)
    (noShebang : start = 0 → read start = 0x23 → start + 1 < count → read (start + 1) ≠ 0x21)
    (noComment : read start = 0x2F → start + 1 < count →
      read (start + 1) ≠ 0x2F ∧ read (start + 1) ≠ 0x2A) :
    scan read count start = ⟨.stop, start⟩ := by
  obtain ⟨space, formFeed, tab, cr, lf⟩ := plain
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
        simp only [ite_eq_right (not_or.mpr ⟨space, formFeed⟩), ite_eq_right tab, ite_eq_right (not_or.mpr ⟨cr, lf⟩),
          ite_eq_right notShebang, ite_eq_right notLine, ite_eq_right notBlock]
      simp [scan, scanWith, inBounds, next, kindEq]
    · simp [scan, scanWith, classify, inBounds, next, space, formFeed, tab, cr, lf]
  · simp [scan, scanWith, inBounds]

theorem scan_comment_leaves_first_line_break {read : Nat → UInt8} (next : start + 1 < count)
    (comment : (scan read count start).kind = .lineComment ∨
      (scan read count start).kind = .shebang) :
    let endOffset := (scan read count start).endOffset
    start + 2 ≤ endOffset ∧ endOffset ≤ count ∧
      (∀ i, start + 2 ≤ i → i < endOffset → read i ≠ 0x0A ∧ read i ≠ 0x0D) ∧
      (endOffset < count → scan read count endOffset =
        ⟨.newline, endOffset + if read endOffset = 0x0D ∧
          endOffset + 1 < count ∧ read (endOffset + 1) = 0x0A then 2 else 1⟩) := by
  have spec := scanRun_spec (fun i => read i != 0x0A && read i != 0x0D) (start + 2) (count - (start + 2))
  have inBounds : start < count := by omega
  have bound : start + 2 + (count - (start + 2)) = count := by omega
  have endEq : (scan read count start).endOffset =
      scanRun (fun i => read i != 0x0A && read i != 0x0D) (start + 2) (count - (start + 2)) := by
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
    let endOffset := scanRun (fun i => read i != 0x0A && read i != 0x0D)
      (start + 2) (count - (start + 2))
    change endOffset < count at beforeEnd
    change endOffset < count → (read endOffset != 0x0A && read endOffset != 0x0D) = false at stop
    change scan read count endOffset =
      ⟨.newline, endOffset + if read endOffset = 0x0D ∧
        endOffset + 1 < count ∧ read (endOffset + 1) = 0x0A then 2 else 1⟩
    by_cases cr : read endOffset = 0x0D
    · by_cases nextLF : endOffset + 1 < count ∧ read (endOffset + 1) = 0x0A
      · simpa [cr, nextLF.1, nextLF.2] using scan_crlf nextLF.1 cr nextLF.2
      · have noLF : endOffset + 1 < count → read (endOffset + 1) ≠ 0x0A :=
          fun next lf => nextLF ⟨next, lf⟩
        simpa [cr, nextLF] using scan_lone_cr beforeEnd cr noLF
    · have lf : read endOffset = 0x0A := by
        by_cases isLF : read endOffset = 0x0A
        · exact isLF
        · have stopped := stop beforeEnd
          simp [isLF, cr] at stopped
      simpa [cr] using scan_lf beforeEnd lf

end LexerTrivia


namespace ParserProofs.SourcePositions

/-- A CRLF pair ends at LF; a lone CR ends a line by itself. -/
@[inline] def lineEndByte (bytes : ByteArray) (index : Nat) : Bool :=
  let byte := bytes[index]!
  if byte == 10 then true
  else if byte == 13 then
    if index + 1 < bytes.size then bytes[index + 1]! != 10 else true
  else false

private def collectLineStarts (bytes : ByteArray) : Nat → List Nat → List Nat
  | 0, starts => starts
  | n + 1, starts =>
    collectLineStarts bytes n (if lineEndByte bytes n then (n + 1) :: starts else starts)

def lineStarts (bytes : ByteArray) : Array Nat :=
  (0 :: collectLineStarts bytes bytes.size []).toArray

private theorem memCollectLineStarts (bytes : ByteArray) (count : Nat) (starts : List Nat)
    (offset : Nat) :
    offset ∈ collectLineStarts bytes count starts ↔
      offset ∈ starts ∨ ∃ i, i < count ∧ lineEndByte bytes i = true ∧ offset = i + 1 := by
  induction count generalizing starts with
  | zero => simp [collectLineStarts]
  | succ n ih =>
    have splitLast :
        (∃ i, i < n + 1 ∧ lineEndByte bytes i = true ∧ offset = i + 1) ↔
        (offset = n + 1 ∧ lineEndByte bytes n = true) ∨ (∃ i, i < n ∧ lineEndByte bytes i = true ∧ offset = i + 1) := by
      constructor
      · rintro ⟨i, hi, lf, atOffset⟩
        by_cases h : i = n
        · subst i
          exact Or.inl ⟨atOffset, lf⟩
        · exact Or.inr ⟨i, by omega, lf, atOffset⟩
      · rintro (⟨same, lf⟩ | ⟨i, hi, lf, atOffset⟩)
        · exact ⟨n, by omega, lf, same⟩
        · exact ⟨i, by omega, lf, atOffset⟩
    rw [collectLineStarts, ih, splitLast]
    by_cases isEnd : lineEndByte bytes n = true <;> simp [isEnd, or_left_comm, or_assoc]

theorem memLineStarts (bytes : ByteArray) (offset : Nat) :
    offset ∈ lineStarts bytes ↔
      offset = 0 ∨ ∃ i, i < bytes.size ∧ lineEndByte bytes i = true ∧ offset = i + 1 := by
  simp [lineStarts, memCollectLineStarts]

private theorem collectLineStartsSorted (bytes : ByteArray) (count : Nat) (starts : List Nat)
    (sorted : starts.Pairwise (· < ·)) (after : ∀ offset ∈ starts, count < offset) :
    (collectLineStarts bytes count starts).Pairwise (· < ·) := by
  induction count generalizing starts with
  | zero => exact sorted
  | succ n ih =>
    rw [collectLineStarts]
    split
    · apply ih
      · exact List.pairwise_cons.mpr ⟨after, sorted⟩
      · intro offset h
        rcases List.mem_cons.mp h with rfl | h
        · omega
        · have := after offset h
          omega
    · exact ih starts sorted (fun offset h => Nat.lt_of_succ_lt (after offset h))

theorem lineStartsSorted (bytes : ByteArray) :
    (lineStarts bytes).toList.Pairwise (· < ·) := by
  apply List.pairwise_cons.mpr
  constructor
  · intro offset member
    rcases (memCollectLineStarts bytes bytes.size [] offset).mp member with empty | ⟨_, _, _, rfl⟩
    · simp at empty
    · omega
  · exact collectLineStartsSorted bytes bytes.size [] (by simp) (by simp)

@[specialize] private def upperBound (start : Nat → Nat) (offset lo hi : Nat) : Nat :=
  if lo < hi then
    let mid := lo + (hi - lo) / 2
    if start mid ≤ offset then upperBound start offset (mid + 1) hi
    else upperBound start offset lo mid
  else lo
termination_by hi - lo
decreasing_by all_goals omega

private theorem upperBoundAtCut (start : Nat → Nat) (offset lo hi cut : Nat)
    (lower : lo ≤ cut) (upper : cut ≤ hi)
    (partition : ∀ i, lo ≤ i → i < hi → (start i ≤ offset ↔ i < cut)) :
    upperBound start offset lo hi = cut := by
  rw [upperBound]
  split
  · dsimp
    rename_i nonempty
    let mid := lo + (hi - lo) / 2
    change (if start mid ≤ offset then upperBound start offset (mid + 1) hi
      else upperBound start offset lo mid) = cut
    have midLower : lo ≤ mid := by dsimp [mid]; omega
    have midUpper : mid < hi := by dsimp [mid]; omega
    have atMid := partition mid midLower midUpper
    split
    · apply upperBoundAtCut start offset (mid + 1) hi cut (by omega) upper
      intro i hlo hhi
      exact partition i (by omega) hhi
    · apply upperBoundAtCut start offset lo mid cut lower (by omega)
      intro i hlo hhi
      exact partition i hlo (by omega)
  · omega
termination_by hi - lo
decreasing_by all_goals omega

structure Window where
  line : Nat
  start : Nat
  stop : Nat

def clampOffset (fileSize : Nat) (offset : Int) : Nat :=
  min offset.toNat fileSize

def prefixAtOffset (start : Nat → Nat) (lineCount fileSize : Nat) (offset : Int) : Window :=
  let stop := clampOffset fileSize offset
  let line := upperBound start stop 0 lineCount - 1
  ⟨line, start line, stop⟩

def windowAtLine (start : Nat → Nat) (lineCount fileSize : Nat) (line character : Int) : Window :=
  if line < 0 then ⟨0, 0, 0⟩
  else if lineCount ≤ line.toNat then ⟨line.toNat, fileSize, fileSize⟩
  else
    let i := line.toNat
    let stop := if character ≤ 0 then start i
      else if i + 1 < lineCount then start (i + 1) else fileSize
    ⟨i, start i, stop⟩

theorem prefixAtOffset_eq (start : Nat → Nat) (lineCount fileSize offset line : Nat)
    (ascending : ∀ i j, i ≤ j → j < lineCount → start i ≤ start j)
    (inBounds : line < lineCount) (afterStart : start line ≤ offset) (withinFile : offset ≤ fileSize)
    (beforeNext : line + 1 < lineCount → offset < start (line + 1)) :
    prefixAtOffset start lineCount fileSize offset = ⟨line, start line, offset⟩ := by
  have cut : upperBound start offset 0 lineCount = line + 1 := by
    apply upperBoundAtCut start offset 0 lineCount (line + 1) (by omega) (by omega)
    intro i _ hi
    constructor
    · intro atOrBefore
      by_cases before : i < line + 1
      · exact before
      · have := ascending (line + 1) i (by omega) hi
        have := beforeNext (by omega)
        omega
    · intro beforeCut
      have := ascending i line (by omega) inBounds
      omega
  simp [prefixAtOffset, clampOffset, Nat.min_eq_left withinFile, cut]

theorem clampOffset_negative (fileSize : Nat) (offset : Int) (negative : offset < 0) :
    clampOffset fileSize offset = 0 := by simp [clampOffset, Int.toNat_of_nonpos (by omega : offset ≤ 0)]

theorem clampOffset_pastEnd (fileSize offset : Nat) (pastEnd : fileSize ≤ offset) :
    clampOffset fileSize offset = fileSize := by simp [clampOffset, Nat.min_eq_right pastEnd]

theorem windowAtLine_negative (start : Nat → Nat) (count fileSize : Nat) (line character : Int)
    (negative : line < 0) : windowAtLine start count fileSize line character = ⟨0, 0, 0⟩ := by
  simp [windowAtLine, negative]

theorem windowAtLine_pastEnd (start : Nat → Nat) (count fileSize line : Nat)
    (character : Int) (pastEnd : count ≤ line) :
    windowAtLine start count fileSize line character = ⟨line, fileSize, fileSize⟩ := by
  have nonnegative : ¬(line : Int) < 0 := by omega
  simp [windowAtLine, pastEnd, nonnegative]

theorem windowAtLine_nonpositiveColumn (start : Nat → Nat) (count fileSize line : Nat)
    (character : Int) (inBounds : line < count) (nonpositive : character ≤ 0) :
    windowAtLine start count fileSize line character = ⟨line, start line, start line⟩ := by
  have nonnegative : ¬(line : Int) < 0 := by omega
  simp [windowAtLine, nonnegative, Nat.not_le_of_lt inBounds, nonpositive]

def isLineBreak (scalar : Char) : Bool :=
  scalar == '\r' || scalar == '\n'

def utf16Width (scalar : Char) : Nat :=
  if scalar.toNat > 0xffff then 2 else 1

def utf16Column (text : List Char) : Nat :=
  text.foldl (fun column scalar => column + utf16Width scalar) 0

def utf8Column (text : List Char) (remaining : Nat) (bytes : Nat := 0) : Nat :=
  match text with
  | [] => bytes
  | scalar :: tail =>
    if remaining = 0 || isLineBreak scalar then bytes
    else utf8Column tail (remaining - utf16Width scalar) (bytes + scalar.utf8Size)

def utf8Length (text : List Char) : Nat :=
  (text.map Char.utf8Size).sum

def utf8ColumnFrom (text : String) (byteOffset remaining : Nat) : Nat :=
  if _h : remaining = 0 then byteOffset
  else
    match String.Pos.Raw.get? text ⟨byteOffset⟩ with
    | none => byteOffset
    | some scalar =>
      if isLineBreak scalar then byteOffset
      else utf8ColumnFrom text (byteOffset + scalar.utf8Size) (remaining - utf16Width scalar)
termination_by remaining
decreasing_by
  have positive : 0 < utf16Width scalar := by unfold utf16Width; split <;> omega
  omega

private theorem scalarAtBoundary (before suffix : List Char) (start : String.Pos.Raw) :
    String.Pos.Raw.utf8GetAux? (before ++ suffix) start ⟨start.byteIdx + utf8Length before⟩ = suffix.head? := by
  induction before generalizing start with
  | nil => cases suffix <;> cases start <;> simp [String.Pos.Raw.utf8GetAux?, utf8Length]
  | cons scalar before ih =>
    have advance : 0 < utf8Length (scalar :: before) := by
      have := Char.utf8Size_pos scalar
      simp [utf8Length]
      omega
    have different : start ≠ ⟨start.byteIdx + utf8Length (scalar :: before)⟩ := by
      intro same
      have eq := congrArg String.Pos.Raw.byteIdx same
      dsimp at eq
      omega
    simp only [List.cons_append, String.Pos.Raw.utf8GetAux?, different, ite_false]
    simpa [utf8Length, Nat.add_assoc] using ih (start + scalar)

private theorem utf8Length_appendScalar (before : List Char) (scalar : Char) :
    utf8Length (before ++ [scalar]) = utf8Length before + scalar.utf8Size := by
  induction before with
  | nil => simp [utf8Length]
  | cons head tail ih =>
    simp [utf8Length, Nat.add_assoc]

private theorem utf8ColumnFrom_atBoundary (before suffix : List Char) (remaining : Nat) :
    utf8ColumnFrom (String.ofList (before ++ suffix)) (utf8Length before) remaining =
      utf8Column suffix remaining (utf8Length before) := by
  induction suffix generalizing before remaining with
  | nil =>
    have atEnd : String.Pos.Raw.get? (String.ofList before) ⟨utf8Length before⟩ = none := by
      simpa [String.Pos.Raw.get?, String.toList_ofList] using scalarAtBoundary before [] 0
    rw [utf8ColumnFrom]
    simp [atEnd, utf8Column]
  | cons scalar suffix ih =>
    have current : String.Pos.Raw.get? (String.ofList (before ++ scalar :: suffix)) ⟨utf8Length before⟩ =
        some scalar := by
      simpa [String.Pos.Raw.get?, String.toList_ofList] using scalarAtBoundary before (scalar :: suffix) 0
    rw [utf8ColumnFrom, utf8Column]
    by_cases zero : remaining = 0
    · simp [zero]
    · rw [dite_eq_right zero, current]
      by_cases lineBreak : isLineBreak scalar = true
      · simp [lineBreak]
      · have next := ih (before ++ [scalar]) (remaining - utf16Width scalar)
        simp [utf8Length_appendScalar] at next
        simpa [zero, lineBreak] using next

theorem utf8ColumnFrom_start (text : String) (remaining : Nat) :
    utf8ColumnFrom text 0 remaining = utf8Column text.toList remaining := by
  have h := utf8ColumnFrom_atBoundary [] text.toList remaining
  simpa [utf8Length, String.ofList_toList] using h

theorem utf16Column_cons (scalar : Char) (tail : List Char) :
    utf16Column (scalar :: tail) = utf16Width scalar + utf16Column tail := by
  have fold (text : List Char) (n : Nat) :
      text.foldl (fun column scalar => column + utf16Width scalar) n = n + utf16Column text := by
    unfold utf16Column
    induction text generalizing n with
    | nil => simp
    | cons head tail ih =>
      simp only [List.foldl_cons]
      rw [ih (n + utf16Width head), ih (0 + utf16Width head)]
      omega
  simpa [utf16Column] using fold tail (utf16Width scalar)

theorem utf8Column_zero (text : List Char) (bytes : Nat) : utf8Column text 0 bytes = bytes := by
  cases text <;> simp [utf8Column]

theorem utf8Column_afterPrefix (before suffix : List Char) (extra bytes : Nat)
    (withinLine : ∀ scalar ∈ before, isLineBreak scalar = false) :
    utf8Column (before ++ suffix) (utf16Column before + extra) bytes =
      utf8Column suffix extra (bytes + utf8Length before) := by
  induction before generalizing bytes with
  | nil => simp [utf16Column, utf8Length]
  | cons scalar before ih =>
    rw [List.cons_append, utf16Column_cons, utf8Column]
    have positive : 0 < utf16Width scalar := by unfold utf16Width; split <;> omega
    have nonzero : utf16Width scalar + utf16Column before + extra ≠ 0 := by omega
    have remaining : utf16Width scalar + utf16Column before + extra - utf16Width scalar =
        utf16Column before + extra := by omega
    simp only [nonzero, decide_false, withinLine scalar (by simp), Bool.or_false,
      Bool.false_eq_true, ite_false, remaining]
    rw [ih (bytes + scalar.utf8Size) (fun c hc => withinLine c (by simp [hc]))]
    simp [utf8Length, Nat.add_assoc]

theorem utf8Column_atBoundary (before suffix : List Char) (bytes : Nat)
    (withinLine : ∀ scalar ∈ before, isLineBreak scalar = false) :
    utf8Column (before ++ suffix) (utf16Column before) bytes = bytes + utf8Length before := by
  simpa [utf8Column_zero] using utf8Column_afterPrefix before suffix 0 bytes withinLine

theorem utf8Column_insideSurrogate (scalar : Char) (suffix : List Char) (bytes : Nat)
    (supplementary : scalar.toNat > 0xffff) (notBreak : isLineBreak scalar = false) :
    utf8Column (scalar :: suffix) 1 bytes = bytes + scalar.utf8Size := by
  simp [utf8Column, utf16Width, supplementary, notBreak, utf8Column_zero]

theorem utf8Column_atLineBreak (scalar : Char) (suffix : List Char) (column bytes : Nat)
    (lineBreak : isLineBreak scalar = true) :
    utf8Column (scalar :: suffix) column bytes = bytes := by
  simp [utf8Column, lineBreak]

theorem utf8Column_pastEnd (before suffix : List Char) (column bytes : Nat)
    (pastEnd : utf16Column before ≤ column)
    (withinLine : ∀ scalar ∈ before, isLineBreak scalar = false)
    (endOfLine : suffix = [] ∨ ∃ scalar tail, suffix = scalar :: tail ∧ isLineBreak scalar = true) :
    utf8Column (before ++ suffix) column bytes = bytes + utf8Length before := by
  obtain ⟨extra, rfl⟩ := Nat.exists_eq_add_of_le pastEnd
  rw [utf8Column_afterPrefix before suffix extra bytes withinLine]
  rcases endOfLine with rfl | ⟨scalar, tail, rfl, h⟩
  · rfl
  · exact utf8Column_atLineBreak scalar tail extra _ h

theorem representedPositionRoundTrips
    (start : Nat → Nat) (lineCount fileSize line : Nat) (before suffix : List Char)
    (ascending : ∀ i j, i ≤ j → j < lineCount → start i ≤ start j)
    (inBounds : line < lineCount)
    (withinFile : start line + utf8Length before ≤ fileSize)
    (beforeNext : line + 1 < lineCount → start line + utf8Length before < start (line + 1))
    (withinLine : ∀ scalar ∈ before, isLineBreak scalar = false) :
    let byteOffset := start line + utf8Length before
    prefixAtOffset start lineCount fileSize byteOffset = ⟨line, start line, byteOffset⟩ ∧
    (windowAtLine start lineCount fileSize line (utf16Column before)).start =
      start line ∧ start line + utf8Column (before ++ suffix) (utf16Column before) = byteOffset := by
  dsimp
  have nonnegative : ¬(line : Int) < 0 := by omega
  rw [← Int.natCast_add, prefixAtOffset_eq start lineCount fileSize _ line ascending inBounds (by omega)
    withinFile beforeNext]
  simp [windowAtLine, nonnegative, Nat.not_le_of_lt inBounds,
    utf8Column_atBoundary before suffix 0 withinLine]

end ParserProofs.SourcePositions

/-
KUU-4773: Lean model of the statement-delimiter depth scan used before
joining AST statement groups across a newline.

Per-token input words are single-bit tags:
  1 `(`, 2 `)`, 4 `[`, 8 `]`, 16 `{`, 32 `}`,
  64 template-expr-start, 128 template-expr-end,
  256 `<`, 512 `>`, 0 anything else.
Angle depths are decoded explicitly but deliberately do not participate in
the final unclosed-delimiter answer.
-/
namespace ParserProofs

inductive USDToken where
  | lParen | rParen | lBracket | rBracket | lBrace | rBrace
  | templateStart | templateEnd | lessThan | greaterThan | other
deriving Repr, DecidableEq

def usdLParen : Nat := 1
def usdRParen : Nat := 2
def usdLBracket : Nat := 4
def usdRBracket : Nat := 8
def usdLBrace : Nat := 16
def usdRBrace : Nat := 32
def usdTemplateStart : Nat := 64
def usdTemplateEnd : Nat := 128
def usdLessThan : Nat := 256
def usdGreaterThan : Nat := 512

def usdDecode (word : Nat) : USDToken :=
  if word == usdLParen then .lParen
  else if word == usdRParen then .rParen
  else if word == usdLBracket then .lBracket
  else if word == usdRBracket then .rBracket
  else if word == usdLBrace then .lBrace
  else if word == usdRBrace then .rBrace
  else if word == usdTemplateStart then .templateStart
  else if word == usdTemplateEnd then .templateEnd
  else if word == usdLessThan then .lessThan
  else if word == usdGreaterThan then .greaterThan
  else .other

structure USDState where
  paren : Nat
  bracket : Nat
  brace : Nat
  template : Nat
deriving Repr, DecidableEq

def USDState.zero : USDState := ⟨0, 0, 0, 0⟩

def usdStep (state : USDState) : USDToken → USDState
  | .lParen => { state with paren := state.paren + 1 }
  | .rParen => { state with paren := state.paren - 1 }
  | .lBracket => { state with bracket := state.bracket + 1 }
  | .rBracket => { state with bracket := state.bracket - 1 }
  | .lBrace => { state with brace := state.brace + 1 }
  | .rBrace => { state with brace := state.brace - 1 }
  | .templateStart => { state with template := state.template + 1 }
  | .templateEnd => { state with template := state.template - 1 }
  | .lessThan | .greaterThan | .other => state

def USDState.hasUnclosed (state : USDState) : Bool :=
  state.paren > 0 || state.bracket > 0 || state.brace > 0 || state.template > 0

def usdScanTokens (tokens : List USDToken) : Bool :=
  (tokens.foldl usdStep USDState.zero).hasUnclosed

def usdScanWords (words : List Nat) : Bool :=
  usdScanTokens (words.map usdDecode)

theorem usd_balanced_delimiters_close :
    usdScanWords [usdLParen, usdLBracket, usdRBracket, usdRParen] = false := by
  decide

theorem usd_unclosed_paren_is_detected :
    usdScanWords [usdLParen, 0] = true := by
  decide

theorem usd_unclosed_bracket_is_detected :
    usdScanWords [usdLBracket, 0] = true := by
  decide

theorem usd_unclosed_brace_is_detected :
    usdScanWords [usdLBrace, 0] = true := by
  decide

theorem usd_unclosed_template_is_detected :
    usdScanWords [usdTemplateStart, 0] = true := by
  decide

theorem usd_closed_template_is_not_unclosed :
    usdScanWords [usdTemplateStart, 0, usdTemplateEnd] = false := by
  decide

theorem usd_extra_closers_saturate_at_zero :
    usdScanWords [usdRParen, usdRBracket, usdRBrace, usdTemplateEnd] = false := by
  decide

theorem usd_angle_brackets_do_not_affect_result :
    usdScanWords [usdLessThan, 0, usdGreaterThan, usdGreaterThan] = false := by
  decide

theorem usd_angle_brackets_do_not_hide_real_delimiters :
    usdScanWords [usdLessThan, usdLParen, usdGreaterThan] = true := by
  decide

end ParserProofs

section

set_option warningAsError true

namespace IdentifierRecognition

@[inline] def isContinue (byte : UInt8) : Bool :=
  byte == 0x5F || (0x41 ≤ byte && byte ≤ 0x5A) ||
    (0x61 ≤ byte && byte ≤ 0x7A) || byte ≥ 0x80 ||
    (0x30 ≤ byte && byte ≤ 0x39)

@[inline] def scanEnd (read : Nat → UInt8) (cursor fuel : Nat) : Nat :=
  LexerTrivia.scanRun (fun index => isContinue (read index)) cursor fuel

theorem scanEnd_stopsAtFirstNonIdentifier (read : Nat → UInt8) (start fuel : Nat) :
    let stop := scanEnd read start fuel
    start ≤ stop ∧ stop ≤ start + fuel ∧
    (∀ index, start ≤ index → index < stop → isContinue (read index) = true) ∧
    (stop < start + fuel → isContinue (read stop) = false) :=
  LexerTrivia.scanRun_spec (fun index => isContinue (read index)) start fuel

private structure KeywordEntry where
  spelling : String
  code : UInt8
  allowsLabelName : Bool

private def keywordEntries : List KeywordEntry := [
  ⟨"as", 1, false⟩, ⟨"break", 2, false⟩, ⟨"class", 3, false⟩,
  ⟨"catch", 4, true⟩, ⟨"continue", 5, false⟩, ⟨"data", 6, true⟩,
  ⟨"do", 7, false⟩, ⟨"else", 8, false⟩, ⟨"false", 9, false⟩,
  ⟨"dynamic", 10, true⟩, ⟨"enum", 11, true⟩, ⟨"external", 12, true⟩,
  ⟨"for", 13, false⟩, ⟨"fun", 14, false⟩, ⟨"if", 15, false⟩,
  ⟨"infix", 16, true⟩, ⟨"in", 17, false⟩, ⟨"is", 18, false⟩,
  ⟨"import", 19, true⟩, ⟨"interface", 20, false⟩, ⟨"finally", 21, true⟩,
  ⟨"null", 22, false⟩, ⟨"operator", 23, true⟩, ⟨"object", 24, false⟩,
  ⟨"package", 25, false⟩, ⟨"return", 26, false⟩, ⟨"super", 27, false⟩,
  ⟨"this", 28, false⟩, ⟨"typealias", 29, false⟩, ⟨"throw", 30, false⟩,
  ⟨"true", 31, false⟩, ⟨"try", 32, false⟩, ⟨"val", 33, false⟩,
  ⟨"var", 34, false⟩, ⟨"while", 35, false⟩, ⟨"when", 36, false⟩,
  ⟨"sealed", 37, true⟩, ⟨"inner", 38, true⟩, ⟨"reified", 39, true⟩,
  ⟨"open", 40, true⟩, ⟨"private", 41, true⟩, ⟨"public", 42, true⟩,
  ⟨"protected", 43, true⟩, ⟨"internal", 44, true⟩, ⟨"override", 45, true⟩,
  ⟨"final", 46, true⟩, ⟨"abstract", 47, true⟩, ⟨"suspend", 48, true⟩,
  ⟨"inline", 49, true⟩, ⟨"expect", 50, true⟩, ⟨"actual", 51, true⟩,
  ⟨"constructor", 52, true⟩, ⟨"companion", 53, true⟩, ⟨"annotation", 54, true⟩,
  ⟨"const", 55, true⟩, ⟨"crossinline", 56, true⟩, ⟨"lateinit", 57, true⟩,
  ⟨"noinline", 58, true⟩, ⟨"tailrec", 59, true⟩, ⟨"vararg", 60, true⟩,
  ⟨"value", 61, true⟩, ⟨"by", 128, true⟩, ⟨"get", 129, true⟩,
  ⟨"set", 130, true⟩, ⟨"field", 131, true⟩, ⟨"property", 132, true⟩,
  ⟨"receiver", 133, true⟩, ⟨"param", 134, true⟩, ⟨"setparam", 135, true⟩,
  ⟨"delegate", 136, true⟩, ⟨"file", 137, true⟩, ⟨"context", 138, true⟩,
  ⟨"where", 139, true⟩, ⟨"init", 140, true⟩, ⟨"out", 142, true⟩
]

private def keywords : List (String × UInt8) :=
  keywordEntries.map fun entry => (entry.spelling, entry.code)

inductive LabelNameKind where
  | identifier
  | backtickedIdentifier
  | keyword (spelling : String)
  | softKeyword (spelling : String)

def labelNameKinds : List LabelNameKind :=
  [.identifier, .backtickedIdentifier] ++
    (keywordEntries.filterMap fun entry =>
      if entry.allowsLabelName then
        some (if entry.code < 128 then .keyword entry.spelling else .softKeyword entry.spelling)
      else none) ++
    -- Swift can construct the soft token even though the lexer emits the hard token.
    [.softKeyword "constructor"]

def mightBeKeyword (width : Nat) : Bool :=
  2 ≤ width && width ≤ 11

private def bucket (word : String) : Fin 128 :=
  ⟨((hash word) % 128).toNat, UInt64.toNat_mod_lt _ (by decide)⟩

private def keywordBuckets : Array (List (String × UInt8)) :=
  Array.ofFn fun index : Fin 128 => keywords.filter fun entry => bucket entry.1 == index

private theorem bucketInBounds (word : String) : (bucket word).val < keywordBuckets.size := by
  simp [keywordBuckets]

private def matchSpelling (word : @& String) : List (String × UInt8) → UInt8
  | [] => 0
  | entry :: rest => if entry.1 == word then entry.2 else matchSpelling word rest

def classify (word : @& String) : UInt8 :=
  matchSpelling word (keywordBuckets[(bucket word).val]'(bucketInBounds word))

private theorem matchSpelling_eq_find (word : String) (entries : List (String × UInt8)) :
    matchSpelling word entries = ((entries.find? (fun entry => entry.1 == word)).map Prod.snd).getD 0 := by
  induction entries with
  | nil => rfl
  | cons entry rest ih =>
    cases h : entry.1 == word <;> simp [matchSpelling, h, ih]

private theorem matchesInBucket (word : String) (entries : List (String × UInt8)) :
    (entries.filter fun entry => bucket entry.1 == bucket word).find? (fun entry => entry.1 == word) =
      entries.find? (fun entry => entry.1 == word) := by
  induction entries with
  | nil => rfl
  | cons entry rest ih =>
    cases h : entry.1 == word
    · simp only [List.filter_cons, List.find?_cons, h]
      split
      · simp only [List.find?_cons, h, ih]
      · exact ih
    · have eq := (beq_iff_eq.mp h : entry.1 = word)
      simp only [List.filter_cons, eq, beq_self_eq_true, ↓reduceIte, List.find?_cons]

theorem classify_eq_firstExactMatch (word : String) :
    classify word = ((keywords.find? (fun entry => entry.1 == word)).map Prod.snd).getD 0 := by
  unfold classify
  simp only [matchSpelling_eq_find, keywordBuckets, Array.getElem_ofFn, matchesInBucket]

private theorem keywordCodesNonzero : keywords.all (fun entry => entry.2 != 0) = true := by
  decide

theorem classify_isKeyword_iff_exactSpelling (word : String) :
    classify word ≠ 0 ↔ word ∈ keywords.map Prod.fst := by
  have found : (keywords.find? (fun entry => entry.1 == word)).isSome ↔ word ∈ keywords.map Prod.fst := by
    simp only [List.find?_isSome, beq_iff_eq, List.mem_map]
  rw [classify_eq_firstExactMatch, ← found]
  cases h : keywords.find? (fun entry => entry.1 == word) with
  | none => simp
  | some entry =>
    have member := List.mem_of_find?_eq_some h
    have nonzero := List.all_eq_true.mp keywordCodesNonzero entry member
    simpa using nonzero

theorem keywordWidths :
    keywords.all (fun entry => mightBeKeyword entry.1.utf8ByteSize) = true := by
  decide

theorem classifiedWidth (word : String) (matched : classify word ≠ 0) :
    mightBeKeyword word.utf8ByteSize = true := by
  obtain ⟨entry, member, rfl⟩ :=
    List.mem_map.mp ((classify_isKeyword_iff_exactSpelling word).mp matched)
  exact List.all_eq_true.mp keywordWidths entry member

end IdentifierRecognition

end
