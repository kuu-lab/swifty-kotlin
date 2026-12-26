set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.NumericLiteralScan

inductive NumericKind where
  | intLiteral
  | longLiteral
  | ulongLiteral
  | uintLiteral
  | floatLiteral
  | doubleLiteral
  deriving DecidableEq, Repr

structure NumDiag where
  code : Nat
  variant : Nat
  rangeStart : Nat
  rangeEnd : Nat
  deriving DecidableEq, Repr

structure ByteInput where
  count : Nat
  read : Nat → Nat

def ByteInput.byteAt (input : ByteInput) (index : Nat) : Nat :=
  if index < input.count then input.read index else 0

def isDecimalDigit (b : Nat) : Bool := 0x30 ≤ b && b ≤ 0x39

def isHexDigit (b : Nat) : Bool :=
  isDecimalDigit b || (0x61 ≤ b && b ≤ 0x66) || (0x41 ≤ b && b ≤ 0x46)

def isBinaryDigit (b : Nat) : Bool := b == 0x30 || b == 0x31

def isOctalDigit (b : Nat) : Bool := 0x30 ≤ b && b ≤ 0x37

def underscore : Nat := 0x5F

/-- One diagnostic emission step. -/
def numEmit (diags : List NumDiag) (code variant rangeStart rangeEnd : Nat) : List NumDiag :=
  diags ++ [{ code := code, variant := variant, rangeStart := rangeStart, rangeEnd := rangeEnd }]

/-- Scan a run of digits (with `_` separators) using the given digit predicate.
    Returns the end cursor and the number of digits consumed. Fuel-bounded. -/
def numScanDigitRun (input : ByteInput) (digitPred : Nat → Bool) (cursor digitCount : Nat) :
    Nat → Nat × Nat
  | 0 => (cursor, digitCount)
  | fuel + 1 =>
    if cursor < input.count then
      let ch := input.byteAt cursor
      if digitPred ch then
        numScanDigitRun input digitPred (cursor + 1) (digitCount + 1) fuel
      else if ch == underscore then
        numScanDigitRun input digitPred (cursor + 1) digitCount fuel
      else
        (cursor, digitCount)
    else
      (cursor, digitCount)

/-- scanPrefixedDigits: digit run plus leading/trailing underscore and
    empty-run diagnostics, in exact emission order. -/
def numScanPrefixedDigits (input : ByteInput) (digitPred : Nat → Bool) (rangeStart fuel : Nat)
    (cursor : Nat) (diags : List NumDiag) : Nat × List NumDiag :=
  let diags1 :=
    if cursor < input.count && input.byteAt cursor == underscore then
      numEmit diags 6 8 cursor (min (cursor + 1) input.count)
    else diags
  let startDigits := cursor
  let (endCursor, digitCount) := numScanDigitRun input digitPred cursor 0 fuel
  if digitCount == 0 then
    (endCursor, numEmit diags1 3 9 rangeStart (min (endCursor + 1) input.count))
  else if endCursor > startDigits && input.byteAt (endCursor - 1) == underscore then
    (endCursor, numEmit diags1 6 10 (endCursor - 1) endCursor)
  else
    (endCursor, diags1)

/-- State for the decimal scan loop. -/
structure NumDecimalState where
  cursor : Nat
  hasDot : Bool
  diags : List NumDiag

/-- scanDecimalDigits loop: digits, underscores, and at most one dot
    (a dot is only consumed when followed by a digit). -/
def numScanDecimalRun (input : ByteInput) (start : Nat) (state : NumDecimalState) :
    Nat → NumDecimalState
  | 0 => state
  | fuel + 1 =>
    if state.cursor < input.count then
      let ch := input.byteAt state.cursor
      if isDecimalDigit ch then
        numScanDecimalRun input start { state with cursor := state.cursor + 1 } fuel
      else if ch == underscore then
        numScanDecimalRun input start { state with cursor := state.cursor + 1 } fuel
      else if ch == 0x2E && !state.hasDot then
        if state.cursor + 1 >= input.count || !isDecimalDigit (input.byteAt (state.cursor + 1)) then
          state
        else
          let diags1 :=
            if state.cursor > start && input.byteAt (state.cursor - 1) == underscore then
              numEmit state.diags 6 10 (state.cursor - 1) state.cursor
            else state.diags
          numScanDecimalRun input start
            { cursor := state.cursor + 1, hasDot := true, diags := diags1 } fuel
      else
        state
    else
      state

/-- scanDecimalDigits including the trailing-underscore check after the loop. -/
def numScanDecimalDigits (input : ByteInput) (start fuel : Nat) (cursor : Nat)
    (diags : List NumDiag) : Nat × Bool × List NumDiag :=
  let scanned := numScanDecimalRun input start { cursor := cursor, hasDot := false, diags := diags } fuel
  let diags1 :=
    if scanned.cursor > start && input.byteAt (scanned.cursor - 1) == underscore then
      numEmit scanned.diags 6 10 (scanned.cursor - 1) scanned.cursor
    else scanned.diags
  (scanned.cursor, scanned.hasDot, diags1)

/-- Consume octal digits and underscores after the unsupported `0o` prefix. -/
def numScanOctalRun (input : ByteInput) (cursor : Nat) : Nat → Nat
  | 0 => cursor
  | fuel + 1 =>
    if cursor < input.count then
      let ch := input.byteAt cursor
      if isOctalDigit ch || ch == underscore then
        numScanOctalRun input (cursor + 1) fuel
      else
        cursor
    else
      cursor

/-- scanNumberPrefix: detect `0x`/`0X`/`0b`/`0B`/`0o`/`0O` and scan their digits.
    Returns (parsedPrefix, isHexOrBin, cursor, diags). -/
def numScanPrefix (input : ByteInput) (start fuel : Nat) (cursor : Nat)
    (diags : List NumDiag) : Bool × Bool × Nat × List NumDiag :=
  if input.byteAt cursor == 0x30 && cursor + 1 < input.count then
    let marker := input.byteAt (cursor + 1)
    if marker == 0x78 || marker == 0x58 then
      let (endCursor, diags1) := numScanPrefixedDigits input isHexDigit start fuel (cursor + 2) diags
      (true, true, endCursor, diags1)
    else if marker == 0x62 || marker == 0x42 then
      let (endCursor, diags1) := numScanPrefixedDigits input isBinaryDigit start fuel (cursor + 2) diags
      (true, true, endCursor, diags1)
    else if marker == 0x6F || marker == 0x4F then
      let cursor1 := cursor + 2
      let diags1 := numEmit diags 3 11 start cursor1
      let endCursor := numScanOctalRun input cursor1 fuel
      (true, false, endCursor, diags1)
    else
      (false, false, cursor, diags)
  else
    (false, false, cursor, diags)

/-- The exponent scan after `e`/`E`: optional sign, then decimal digits. -/
def numScanExponent (input : ByteInput) (start fuel : Nat) (cursor : Nat)
    (diags : List NumDiag) : Nat × List NumDiag :=
  if cursor < input.count && (input.byteAt cursor == 0x45 || input.byteAt cursor == 0x65) then
    let cursor1 := cursor + 1
    let cursor2 :=
      if cursor1 < input.count &&
          (input.byteAt cursor1 == 0x2B || input.byteAt cursor1 == 0x2D) then
        cursor1 + 1
      else cursor1
    let (endCursor, diags1) := numScanPrefixedDigits input isDecimalDigit start fuel cursor2 diags
    (endCursor, diags1)
  else
    (cursor, diags)

/-- Count decimal digits in `input[pos, pos+len)` scanning backwards by fuel. -/
def numCountDigitsInRange (input : ByteInput) (pos : Nat) : Nat → Nat → Nat
  | 0, acc => acc
  | fuel + 1, acc =>
    let idx := pos - (fuel + 1)
    numCountDigitsInRange input pos fuel
      (acc + (if isDecimalDigit (input.byteAt idx) then 1 else 0))

/-- Suffix handling: unsigned `u`/`U` (possibly followed by `L`/`l`). -/
def numUnsignedSuffix (input : ByteInput) (cursor : Nat) (hasDot hasExponent : Bool)
    (diags : List NumDiag) : NumericKind × Nat × List NumDiag :=
  let diags1 :=
    if hasDot || hasExponent then
      numEmit diags 3 2 cursor (cursor + 1)
    else diags
  let textEnd := cursor + 1
  let nextByte := input.byteAt textEnd
  if textEnd < input.count && nextByte == 0x4C then
    (.ulongLiteral, textEnd + 1, diags1)
  else if textEnd < input.count && nextByte == 0x6C then
    (.ulongLiteral, textEnd + 1, numEmit diags1 3 3 textEnd (textEnd + 1))
  else
    (.uintLiteral, textEnd, diags1)

/-- Suffix handling: `L` (uppercase) or `l` (lowercase, which also errors). -/
def numLongSuffix (_input : ByteInput) (cursor : Nat) (lower : Bool) (hasDot hasExponent : Bool)
    (diags : List NumDiag) : NumericKind × Nat × List NumDiag :=
  let diags1 :=
    if lower then numEmit diags 3 5 cursor (cursor + 1) else diags
  let diags2 :=
    if hasDot || hasExponent then
      numEmit diags1 3 4 cursor (cursor + 1)
    else diags1
  (.longLiteral, cursor + 1, diags2)

/-- Suffix handling: `f`/`F` float suffix. -/
def numFloatSuffix (cursor : Nat) (isHexOrBin : Bool)
    (diags : List NumDiag) : NumericKind × Nat × List NumDiag :=
  let diags1 :=
    if isHexOrBin then numEmit diags 3 6 cursor (cursor + 1) else diags
  (.floatLiteral, cursor + 1, diags1)

/-- Suffix handling: unsupported `d`/`D` double suffix. -/
def numDoubleSuffix (cursor : Nat)
    (diags : List NumDiag) : NumericKind × Nat × List NumDiag :=
  (.doubleLiteral, cursor + 1, numEmit diags 3 7 cursor (cursor + 1))

/-- No suffix: double when a dot or exponent was scanned, int otherwise. -/
def numPlainKind (hasDot hasExponent : Bool) (cursor : Nat)
    (diags : List NumDiag) : NumericKind × Nat × List NumDiag :=
  if hasDot || hasExponent then
    (.doubleLiteral, cursor, diags)
  else
    (.intLiteral, cursor, diags)

/-- Suffix dispatch on the byte at the cursor. -/
def numScanSuffix (input : ByteInput) (cursor : Nat) (isHexOrBin hasDot hasExponent : Bool)
    (diags : List NumDiag) : NumericKind × Nat × List NumDiag :=
  if cursor < input.count then
    let suffix := input.byteAt cursor
    if suffix == 0x75 || suffix == 0x55 then
      numUnsignedSuffix input cursor hasDot hasExponent diags
    else if suffix == 0x4C then
      numLongSuffix input cursor false hasDot hasExponent diags
    else if suffix == 0x6C then
      numLongSuffix input cursor true hasDot hasExponent diags
    else if suffix == 0x46 || suffix == 0x66 then
      numFloatSuffix cursor isHexOrBin diags
    else if suffix == 0x44 || suffix == 0x64 then
      numDoubleSuffix cursor diags
    else
      numPlainKind hasDot hasExponent cursor diags
  else
    numPlainKind hasDot hasExponent cursor diags

/-- scanNumber: full numeric literal scan starting at `start` with the scan
    cursor initially at `cursor0` (the lexer's current offset). Returns
    (kind, textEnd, diagnostics) where textEnd is the exclusive token end. -/
def scanNumericLiteral (input : ByteInput) (start cursor0 : Nat) : NumericKind × Nat × List NumDiag :=
  let fuel := input.count + 2
  let (parsedPrefix, isHexOrBin, cursor1, diags1) := numScanPrefix input start fuel cursor0 []
  let (cursor2, hasDot, diags2) :=
    if parsedPrefix then (cursor1, false, diags1)
    else numScanDecimalDigits input start fuel cursor1 diags1
  let (cursor3, hasExponent, diags3) :=
    if parsedPrefix then (cursor2, false, diags2)
    else
      let (endCursor, diags') := numScanExponent input start fuel cursor2 diags2
      (endCursor, endCursor != cursor2, diags')
  let diags4 :=
    if !parsedPrefix && !hasDot && !hasExponent then
      let digitCount := numCountDigitsInRange input cursor3 (cursor3 - start) 0
      if digitCount > 1 && input.byteAt start == 0x30 then
        numEmit diags3 5 1 start cursor3
      else diags3
    else diags3
  numScanSuffix input cursor3 isHexOrBin hasDot hasExponent diags4

end ParserProofs.NumericLiteralScan
end

section
section
namespace ParserProofs.StringLiteralScan

inductive QuoteKind where
  | regular
  | raw
  | multiDollar (dollarCount : Nat)
  | multiDollarRaw (dollarCount : Nat)
  deriving DecidableEq, Repr

inductive Token where
  | quote (kind : QuoteKind)
  | templateExpressionStart
  | templateExpressionEnd
  | templateSimpleNameStart
  | other
  | eof
  deriving DecidableEq, Repr

structure Input where
  count : Nat
  read : Nat → Token

inductive Stop where
  | closingQuote
  | endOfInput
  | unterminatedInterpolation
  | fuelExhausted
  deriving DecidableEq, Repr

structure Interpolations where
  simpleName : Bool := false
  expression : Bool := false
  deriving DecidableEq, Repr

structure Result where
  stop : Stop
  endIndex : Nat
  interpolations : Interpolations
  deriving DecidableEq, Repr

def scanBody (input : Input) (delimiter : QuoteKind) (cursor depth : Nat)
    (interpolations : Interpolations) : Nat → Result
  | 0 => ⟨.fuelExhausted, cursor, interpolations⟩
  | fuel + 1 =>
    if cursor < input.count then
      match input.read cursor with
      | .quote kind =>
        if depth == 0 && kind == delimiter then
          ⟨.closingQuote, cursor + 1, interpolations⟩
        else
          scanBody input delimiter (cursor + 1) depth interpolations fuel
      | .templateExpressionStart =>
        let nextInterpolations :=
          if depth == 0 then { interpolations with expression := true } else interpolations
        scanBody input delimiter (cursor + 1) (depth + 1) nextInterpolations fuel
      | .templateExpressionEnd =>
        let nextDepth := if depth == 0 then 0 else depth - 1
        scanBody input delimiter (cursor + 1) nextDepth interpolations fuel
      | .templateSimpleNameStart =>
        let nextInterpolations :=
          if depth == 0 then { interpolations with simpleName := true } else interpolations
        scanBody input delimiter (cursor + 1) depth nextInterpolations fuel
      | .eof =>
        let stop := if depth == 0 then .endOfInput else .unterminatedInterpolation
        ⟨stop, cursor + 1, interpolations⟩
      | .other => scanBody input delimiter (cursor + 1) depth interpolations fuel
    else
      let stop := if depth == 0 then .endOfInput else .unterminatedInterpolation
      ⟨stop, cursor, interpolations⟩

theorem matchingQuoteStopsImmediately
    (input : Input) (delimiter : QuoteKind) (cursor fuel : Nat)
    (interpolations : Interpolations)
    (within : cursor < input.count)
    (matching : input.read cursor = .quote delimiter) :
    scanBody input delimiter cursor 0 interpolations (fuel + 1) =
      ⟨.closingQuote, cursor + 1, interpolations⟩ := by
  simp [scanBody, within, matching]

theorem matchingQuoteInsideInterpolationContinues
    (input : Input) (delimiter : QuoteKind) (cursor depth fuel : Nat)
    (interpolations : Interpolations)
    (within : cursor < input.count)
    (nested : depth > 0)
    (matching : input.read cursor = .quote delimiter) :
    scanBody input delimiter cursor depth interpolations (fuel + 1) =
      scanBody input delimiter (cursor + 1) depth interpolations fuel := by
  simp [scanBody, within, matching, Nat.ne_of_gt nested]

theorem mismatchingQuoteContinues
    (input : Input) (delimiter kind : QuoteKind) (cursor fuel : Nat)
    (interpolations : Interpolations)
    (within : cursor < input.count)
    (mismatch : kind ≠ delimiter)
    (token : input.read cursor = .quote kind) :
    scanBody input delimiter cursor 0 interpolations (fuel + 1) =
      scanBody input delimiter (cursor + 1) 0 interpolations fuel := by
  simp [scanBody, within, token, mismatch]

theorem templateEndRestoresOuterLevel
    (input : Input) (delimiter : QuoteKind) (cursor fuel : Nat)
    (interpolations : Interpolations)
    (within : cursor < input.count)
    (templateEnd : input.read cursor = .templateExpressionEnd) :
    scanBody input delimiter cursor 1 interpolations (fuel + 1) =
      scanBody input delimiter (cursor + 1) 0 interpolations fuel := by
  simp [scanBody, within, templateEnd]

theorem eofStopsAtItsResumePosition
    (input : Input) (delimiter : QuoteKind) (cursor depth fuel : Nat)
    (interpolations : Interpolations)
    (within : cursor < input.count)
    (eof : input.read cursor = .eof) :
    (scanBody input delimiter cursor depth interpolations (fuel + 1)).endIndex = cursor + 1 := by
  simp [scanBody, within, eof]

theorem exhaustedInputStopsAtResumePosition
    (input : Input) (delimiter : QuoteKind) (cursor depth fuel : Nat)
    (interpolations : Interpolations)
    (atEnd : cursor = input.count) :
    (scanBody input delimiter cursor depth interpolations (fuel + 1)).stop =
        (if depth == 0 then .endOfInput else .unterminatedInterpolation) ∧
      (scanBody input delimiter cursor depth interpolations (fuel + 1)).endIndex = cursor := by
  simp [scanBody, atEnd]

theorem scanEndIndexWithinInput
    (input : Input) (delimiter : QuoteKind) (cursor depth fuel : Nat)
    (interpolations : Interpolations) (valid : cursor ≤ input.count) :
    cursor ≤ (scanBody input delimiter cursor depth interpolations fuel).endIndex ∧
      (scanBody input delimiter cursor depth interpolations fuel).endIndex ≤ input.count := by
  induction fuel generalizing cursor depth interpolations <;> grind [scanBody]

theorem scanFuelDoesNotExhaust
    (input : Input) (delimiter : QuoteKind) (cursor depth fuel : Nat)
    (interpolations : Interpolations)
    (valid : cursor ≤ input.count)
    (enough : input.count - cursor + 1 ≤ fuel) :
    (scanBody input delimiter cursor depth interpolations fuel).stop ≠ .fuelExhausted := by
  induction fuel generalizing cursor depth interpolations <;> grind [scanBody]

end ParserProofs.StringLiteralScan
end

section
namespace ParserProofs.StringTemplateLowering

inductive Step where
  | literal (index : Nat)
  | interpolate (index : Nat)
  | empty
  | useFirst
  | concatenate (right : Nat)
  deriving DecidableEq, Repr

def lowerParts (kinds : ByteArray) : Array Step := Id.run do
  let mut steps := #[]
  for index in [:kinds.size] do
    steps := steps.push (if kinds[index]! == 0 then .literal index else .interpolate index)
  return steps

def finish (count : Nat) : Array Step :=
  if count == 0 then #[.empty]
  else #[.useFirst] ++ (Array.range (count - 1)).map (fun index => .concatenate (index + 1))

def plan (kinds : ByteArray) : Array Step :=
  lowerParts kinds ++ finish kinds.size

inductive Conversion where
  | identity
  | nullableString
  | runtime
  deriving DecidableEq, Repr

def conversion (hasType exactString stringBase nullable : Bool) : Conversion :=
  if !hasType || exactString then .identity
  else if stringBase && nullable then .nullableString
  else .runtime

theorem empty_template : plan ⟨#[]⟩ = #[.empty] := by decide +kernel

theorem single_part_is_returned : plan ⟨#[1]⟩ = #[.interpolate 0, .useFirst] := by decide +kernel

theorem all_parts_are_lowered_before_left_associated_concatenation :
    plan ⟨#[0, 1, 1, 0]⟩ =
      #[.literal 0, .interpolate 1, .interpolate 2, .literal 3,
        .useFirst, .concatenate 1, .concatenate 2, .concatenate 3] := by decide +kernel

theorem absent_type_and_exact_string_are_identity :
    conversion false false false false = .identity ∧ conversion true true true false = .identity :=
  ⟨rfl, rfl⟩

theorem nullable_string_has_own_conversion :
    conversion true false true true = .nullableString ∧ conversion true false false true = .runtime :=
  ⟨rfl, rfl⟩

end ParserProofs.StringTemplateLowering
end
end
