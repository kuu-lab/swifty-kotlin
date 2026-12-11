import Init

namespace ParserProofs.SourcePositions

private def collectLineStarts (bytes : ByteArray) : Nat → List Nat → List Nat
  | 0, starts => starts
  | n + 1, starts =>
    collectLineStarts bytes n (if bytes[n]! = 10 then (n + 1) :: starts else starts)

def lineStarts (bytes : ByteArray) : Array Nat :=
  (0 :: collectLineStarts bytes bytes.size []).toArray

private theorem memCollectLineStarts (bytes : ByteArray) (count : Nat) (starts : List Nat)
    (offset : Nat) :
    offset ∈ collectLineStarts bytes count starts ↔
      offset ∈ starts ∨ ∃ i, i < count ∧ bytes[i]! = 10 ∧ offset = i + 1 := by
  induction count generalizing starts with
  | zero => simp [collectLineStarts]
  | succ n ih =>
    have splitLast :
        (∃ i, i < n + 1 ∧ bytes[i]! = 10 ∧ offset = i + 1) ↔
        (offset = n + 1 ∧ bytes[n]! = 10) ∨ (∃ i, i < n ∧ bytes[i]! = 10 ∧ offset = i + 1) := by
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
    by_cases isLF : bytes[n]! = 10 <;> simp [isLF, or_left_comm, or_assoc]

theorem memLineStarts (bytes : ByteArray) (offset : Nat) :
    offset ∈ lineStarts bytes ↔
      offset = 0 ∨ ∃ i, i < bytes.size ∧ bytes[i]! = 10 ∧ offset = i + 1 := by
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
