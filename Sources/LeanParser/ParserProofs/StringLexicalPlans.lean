import Init.Data.String.Basic
import Init.Omega
import ParserProofs.FrontendLexer
import ParserProofs.Runtime.FrontendLexerRuntime

section

/- Original module: StringTemplateLexing. -/

/-! Lexical string/template scanning: identifiers, quotes, interpolation widths and body events. -/

section
namespace TemplateIdentifier

/-- ASCII scalars are passed directly. For other scalars, the host supplies
    Unicode ID_Start and ID_Continue in bits 21 and 22. -/
def accepts (scalar : UInt32) (isStart : Bool) : Bool :=
  if scalar < 0x80 then
    let lower := scalar ||| 0x20
    (0x61 ≤ lower && lower ≤ 0x7A) || scalar == 0x5F ||
      (!isStart && 0x30 ≤ scalar && scalar ≤ 0x39)
  else
    scalar &&& (if isStart then 0x200000 else 0x400000) != 0

theorem unicodeStartUsesIDStart (scalar : UInt32) (h : ¬ scalar < 0x80) :
    accepts scalar true = (scalar &&& 0x200000 != 0) := by
  simp [accepts, h]

theorem unicodeContinuationUsesIDContinue (scalar : UInt32) (h : ¬ scalar < 0x80) :
    accepts scalar false = (scalar &&& 0x400000 != 0) := by
  simp [accepts, h]

theorem dollarStopsName : accepts 0x24 true = false ∧ accepts 0x24 false = false := by
  decide

def utf8Width (scalar : UInt32) : Nat :=
  let value := scalar &&& 0x1FFFFF
  if value ≤ 0x7F then 1
  else if value ≤ 0x7FF then 2
  else if value ≤ 0xFFFF then 3
  else 4

theorem utf8WidthOfScalar (scalar : UInt32) (c : Char)
    (value : scalar &&& 0x1FFFFF = c.val) : utf8Width scalar = c.utf8Size := by
  simp [utf8Width, value, Char.utf8Size]

def acceptedWidth (scalar : UInt32) (isStart : Bool) : Nat :=
  if accepts scalar isStart then utf8Width scalar else 0

/-- Read only scalar boundaries. The byte limit bounds the reads even for
    a reader whose classification or scalar value does not fit the source. -/
@[specialize] def scan (read : Nat → UInt32) (limit : Nat) (start : Nat) (isStart : Bool) : Nat :=
  if start < limit then
    let width := acceptedWidth (read start) isStart
    if 0 < width ∧ width ≤ limit - start then
      scan read limit (start + width) false
    else start
  else start
termination_by limit - start

/-- Each step consumes one accepted scalar at its UTF-8 width. After the
    first scalar, the scan applies the continuation rule. -/
inductive Prefix (read : Nat → UInt32) : Nat → Bool → Nat → Prop where
  | empty : Prefix read start isStart start
  | next (accepted : accepts (read start) isStart = true)
      (rest : Prefix read (start + utf8Width (read start)) false stop) :
      Prefix read start isStart stop

theorem Prefix.ordered {read : Nat → UInt32} (path : Prefix read start isStart stop) : start ≤ stop := by
  induction path with
  | empty => exact Nat.le_refl _
  | next _ _ ih => omega

theorem scanStopsAtFirstRejection (read : Nat → UInt32) (limit start : Nat) (isStart : Bool)
    (inBounds : start ≤ limit) :
    let stop := scan read limit start isStart
    Prefix read start isStart stop ∧ stop ≤ limit ∧
      (stop = limit ∨ acceptedWidth (read stop) (isStart && stop == start) = 0 ∨
        limit - stop < acceptedWidth (read stop) (isStart && stop == start)) := by
  rw [scan]
  split
  next beforeEnd =>
    dsimp only
    let width := acceptedWidth (read start) isStart
    split
    next fits =>
      change 0 < width ∧ width ≤ limit - start at fits
      have later := scanStopsAtFirstRejection read limit (start + width) false (by omega)
      have accepted : accepts (read start) isStart = true := by
        cases h : accepts (read start) isStart
        · simp [width, acceptedWidth, h] at fits
        · rfl
      have pastStart : scan read limit (start + width) false ≠ start := by
        have := later.1.ordered
        omega
      change Prefix read start isStart (scan read limit (start + width) false) ∧ _
      refine ⟨.next accepted ?_, later.2.1, ?_⟩
      · simpa [width, acceptedWidth, accepted] using later.1
      · have sameStart : (scan read limit (start + width) false == start) = false :=
          beq_eq_false_iff_ne.mpr pastStart
        change _ ∨ acceptedWidth _ (isStart && (scan read limit (start + width) false == start)) = 0 ∨
          _ < acceptedWidth _ (isStart && (scan read limit (start + width) false == start))
        rw [sameStart, Bool.and_false]
        simpa using later.2.2
    next rejected =>
      refine ⟨.empty, inBounds, Or.inr ?_⟩
      simp only [beq_self_eq_true, Bool.and_true]
      omega
  next atEnd =>
    exact ⟨.empty, inBounds, Or.inl (by omega)⟩
termination_by limit - start

end TemplateIdentifier
end

section
namespace ParserProofs.TemplateQuotedLiteral

private def isTripleQuote (readByte : Nat → UInt8) (cursor : Nat) : Bool :=
  readByte cursor == 0x22 && readByte (cursor + 1) == 0x22 && readByte (cursor + 2) == 0x22

private def scanRaw (readByte : Nat → UInt8) (count cursor : Nat) : Nat :=
  if cursor + 2 < count then
    if isTripleQuote readByte cursor then cursor + 3
    else scanRaw readByte count (cursor + 1)
  else count
termination_by count - cursor

private def scanOrdinary (readByte : Nat → UInt8) (quote : UInt8) (count cursor : Nat) : Nat :=
  if cursor < count then
    let current := readByte cursor
    if current == quote then cursor + 1
    else if current == 0x5C then
      if cursor + 1 < count then scanOrdinary readByte quote count (cursor + 2)
      else count
    else scanOrdinary readByte quote count (cursor + 1)
  else count
termination_by count - cursor

def scan (readByte : Nat → UInt8) (count start : Nat) : Nat :=
  if start < count then
    let quote := readByte start
    if quote == 0x22 || quote == 0x27 then
      if start + 2 < count && isTripleQuote readByte start then
        scanRaw readByte count (start + 3)
      else
        scanOrdinary readByte quote count (start + 1)
    else start
  else count

end ParserProofs.TemplateQuotedLiteral
end

section
namespace ParserProofs

abbrev SBEvent := Nat × Nat × Nat

/- Scan event layout (type, byte start, byte end), relative to the current segment.
   0: text, 1: closing quote, 2: escape, 3: invalid escape, 4: newline,
   5: braced interpolation, 6: simple name (includes the name except for a
   backticked name, where the caller scans from end), 7: unterminated string. -/

private def sbFinish (pos segStart : Nat) (event : SBEvent) (acc : List SBEvent) : List SBEvent :=
  let acc := if pos > segStart then (0, segStart, pos) :: acc else acc
  (event :: acc).reverse

@[specialize] private def sbScan (read : Nat → UInt8) (scalarAt : Nat → UInt32)
    (limit pos segStart : Nat) (acc : List SBEvent) : List SBEvent :=
  if pos < limit then
    let b := read pos
    if b == 0x22 then
      sbFinish pos segStart (1, pos, pos + 1) acc
    else if b == 0x0A || b == 0x0D then
      sbScan read scalarAt limit (pos + 1) segStart ((4, pos, pos + 1) :: acc)
    else if b == 0x5C then
      if pos + 1 < limit then
        let next := read (pos + 1)
        if next == 0x75 then
          let advance := if pos + 6 ≤ limit then 6 else 2
          let stop := pos + advance
          let valid := if pos + 6 ≤ limit then
            (Runtime.LexerByteScans.scanUnicodeEscape
              ⟨5, next, read (pos + 2), read (pos + 3), read (pos + 4), read (pos + 5)⟩).isSome
            else false
          let (kind, segment) := if valid then (2, segStart) else (3, stop)
          sbScan read scalarAt limit stop segment ((kind, pos, stop) :: acc)
        else
          let stop := pos + 2
          let (kind, segment) := if (LexerEscapes.simpleEscape next.toNat).isSome then (2, segStart) else (3, stop)
          sbScan read scalarAt limit stop segment ((kind, pos, stop) :: acc)
      else
        sbFinish limit segStart (7, limit, limit) ((2, pos, pos + 1) :: acc)
    else if b == 0x24 && pos + 1 < limit then
      let nameStart := pos + 1
      let next := read nameStart
      if next == 0x7B then
        sbFinish pos segStart (5, pos, pos + 2) acc
      else if next == 0x60 then
        sbFinish pos segStart (6, pos, nameStart) acc
      else
        let nameEnd := TemplateIdentifier.scan scalarAt limit nameStart true
        if nameEnd > nameStart then
          sbFinish pos segStart (6, pos, nameEnd) acc
        else
          sbScan read scalarAt limit nameStart segStart acc
    else
      sbScan read scalarAt limit (pos + 1) segStart acc
  else
    sbFinish pos segStart (7, pos, pos) acc
termination_by limit - pos
decreasing_by all_goals simp_wf; first | omega | (split <;> omega)

@[specialize] def sbScanBody (read : Nat → UInt8) (scalarAt : Nat → UInt32) (count : Nat) : List SBEvent :=
  sbScan read scalarAt count 0 0 []

end ParserProofs
end

end

section

/- Original module: KotlinStringEscapeDecoding. -/

set_option warningAsError true

namespace ParserProofs.KotlinStringEscapeDecoding

open ParserProofs.Runtime.LexerByteScans (SmallByteSlice hexDigitValue scanUnicodeEscape)

private def simpleEscape : UInt8 → Option Nat
  | 0x6E => some 0x0A
  | 0x74 => some 0x09
  | 0x72 => some 0x0D
  | 0x22 => some 0x22
  | 0x27 => some 0x27
  | 0x5C => some 0x5C
  | 0x24 => some 0x24
  | 0x62 => some 0x08
  | _ => none

private def unicodeAt (input : ByteArray) (start : Nat) : Option Nat := do
  let escapeLetter ← input[start]?
  if escapeLetter != 0x75 then none else
    let first ← input[start + 1]?
    let second ← input[start + 2]?
    let third ← input[start + 3]?
    let fourth ← input[start + 4]?
    -- Swift's UInt32 radix parser also accepted a leading plus and negative zero.
    if first == 0x2B || first == 0x2D then
      let a ← hexDigitValue second
      let b ← hexDigitValue third
      let c ← hexDigitValue fourth
      let value := a.val * 256 + b.val * 16 + c.val
      if first == 0x2B || value == 0 then some value else none
    else
      let slice : SmallByteSlice := ⟨5, escapeLetter, first, second, third, fourth⟩
      return (← scanUnicodeEscape slice).codeUnit.val

private def combineSurrogates (high low : Nat) : Nat :=
  0x10000 + (high - 0xD800) * 1024 + (low - 0xDC00)

theorem combinedSurrogateIsSupplementary (high low : Nat)
    (highRange : 0xD800 ≤ high ∧ high ≤ 0xDBFF)
    (lowRange : 0xDC00 ≤ low ∧ low ≤ 0xDFFF) :
    0x10000 ≤ combineSurrogates high low ∧ combineSurrogates high low ≤ 0x10FFFF := by
  unfold combineSurrogates
  omega

structure Edit where
  start : Nat
  endOffset : Nat
  scalar : Option Nat
  deriving DecidableEq, Repr

private def unicodeEdit (input : ByteArray) (cursor : Nat) : Option Edit := do
  let first ← unicodeAt input (cursor + 1)
  if (0xD800 ≤ first && first ≤ 0xDBFF) && input[cursor + 6]? == some 0x5C then
    if let some low := unicodeAt input (cursor + 7) then
      if 0xDC00 ≤ low && low ≤ 0xDFFF then
        return ⟨cursor, cursor + 12, some (combineSurrogates first low)⟩
  return ⟨cursor, cursor + 6, some first⟩

private def scan (input : ByteArray) (cursor : Nat) (edits : Array Edit) : Nat → Array Edit
  | 0 => edits
  | fuel + 1 =>
    if cursor ≥ input.size then edits
    else if input[cursor]? != some 0x5C then scan input (cursor + 1) edits fuel
    else
      match input[cursor + 1]? with
      | none => edits
      | some 0x75 =>
        match unicodeEdit input cursor with
        | none => scan input (cursor + 2) edits fuel
        | some edit => scan input edit.endOffset (edits.push edit) fuel
      | some next =>
        let edit := match simpleEscape next with
          | some scalar => ⟨cursor, cursor + 2, some scalar⟩
          | none => ⟨cursor, cursor + 1, none⟩
        scan input (cursor + 2) (edits.push edit) fuel

def decode (input : ByteArray) : Array Edit :=
  scan input 0 #[] input.size

end ParserProofs.KotlinStringEscapeDecoding

end

section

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
  · simp [decideInterpolation, valid]
  · simp [decideInterpolation, literalDecision, valid]

theorem simpleInterpolationStartsIffWidthIsSatisfied
    (following : FollowingByte) (isSimple : following = .backticked ∨ following = .identifierStart) :
    (decideInterpolation requiredWidth runLength following).kind = .simpleName ↔
      0 < requiredWidth ∧ requiredWidth ≤ runLength := by
  rcases isSimple with backticked | identifier
  · subst following
    by_cases valid : 0 < requiredWidth ∧ requiredWidth ≤ runLength
    · simp [decideInterpolation, valid]
    · simp [decideInterpolation, literalDecision, valid]
  · subst following
    by_cases valid : 0 < requiredWidth ∧ requiredWidth ≤ runLength
    · simp [decideInterpolation, valid]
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

end
