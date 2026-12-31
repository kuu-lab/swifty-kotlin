import ParserProofs.FrontendLexer
import ParserProofs.Runtime.TokenInput
import ParserProofs.Runtime.TypeArgumentScans


set_option warningAsError true

namespace ParserProofs.Runtime.BacktickedIdentifierFFI

open BacktickedIdentifier

@[extern "kswiftk_lean_backticked_identifier_byte"]
opaque byteAt (base count index : USize) : UInt8

-- @describe borrowedByteScan ParserProofs.Runtime.BacktickedIdentifierFFI.scanBytes ParserProofs.Runtime.BacktickedIdentifierFFI.byteAt
@[export kswiftk_lean_backticked_identifier_scan]
def scanBytes (base count start : USize) : UInt64 :=
  let result := scan (fun index => byteAt base count index.toUSize) start.toNat (count.toNat - start.toNat)
  let diagnostic : UInt64 := if result.needsDiagnostic then 1 else 0
  (result.endOffset.toUInt64 <<< 1) ||| diagnostic

end ParserProofs.Runtime.BacktickedIdentifierFFI

/-
Record-shaped nested block comment scan for the generated scan binding.
-/

namespace ParserProofs.Runtime.BlockCommentScan

open ParserProofs

structure Input where
  bytes : ByteArray

structure Result where
  terminated : Bool
  consumed : UInt64

-- @describe word ParserProofs.Runtime.BlockCommentScan.run
def run (input : Input) : Result :=
  let outcome := bcScanBody input.bytes.toList
  ⟨outcome.terminated, UInt64.ofNat outcome.consumed⟩

end ParserProofs.Runtime.BlockCommentScan

set_option warningAsError true

namespace ParserProofs.Runtime.LexerByteScans

structure SmallByteSlice where
  count : Nat
  first : UInt8
  second : UInt8
  third : UInt8
  fourth : UInt8
  fifth : UInt8

def SmallByteSlice.byteAt (input : SmallByteSlice) (index : Nat) : Option UInt8 :=
  if index ≥ input.count then none
  else
    match index with
    | 0 => some input.first
    | 1 => some input.second
    | 2 => some input.third
    | 3 => some input.fourth
    | 4 => some input.fifth
    | _ => none

def hexDigitValue (byte : UInt8) : Option (Fin 16) :=
  let value := byte.toNat
  if h : 48 ≤ value ∧ value ≤ 57 then
    some ⟨value - 48, by omega⟩
  else if h : 65 ≤ value ∧ value ≤ 70 then
    some ⟨value - 55, by omega⟩
  else if h : 97 ≤ value ∧ value ≤ 102 then
    some ⟨value - 87, by omega⟩
  else
    none

structure UnicodeEscapeResult (input : SmallByteSlice) where
  codeUnit : Fin 65536
  available : 5 ≤ input.count

def scanUnicodeEscape (input : SmallByteSlice) : Option (UnicodeEscapeResult input) := do
  if enough : 5 ≤ input.count then
    let prefixByte ← input.byteAt 0
    if prefixByte.toNat != 117 then none
    let byte0 ← input.byteAt 1
    let byte1 ← input.byteAt 2
    let byte2 ← input.byteAt 3
    let byte3 ← input.byteAt 4
    let digit0 ← hexDigitValue byte0
    let digit1 ← hexDigitValue byte1
    let digit2 ← hexDigitValue byte2
    let digit3 ← hexDigitValue byte3
    let value := digit0.val * 4096 + digit1.val * 256 + digit2.val * 16 + digit3.val
    if h : value < 65536 then
      some ⟨⟨value, h⟩, enough⟩
    else
      none
  else
    none

inductive UTF8Width where
  | one
  | two
  | three
  | four
  deriving DecidableEq, Repr

def UTF8Width.byteCount : UTF8Width → Nat
  | .one => 1
  | .two => 2
  | .three => 3
  | .four => 4

def UTF8Width.minimumScalar : UTF8Width → Nat
  | .one => 0
  | .two => 128
  | .three => 2048
  | .four => 65536

def leadingWidth (byte : UInt8) : Option UTF8Width :=
  let value := byte.toNat
  if value ≤ 127 then some .one
  else if 194 ≤ value ∧ value ≤ 223 then some .two
  else if 224 ≤ value ∧ value ≤ 239 then some .three
  else if 240 ≤ value ∧ value ≤ 244 then some .four
  else none

def initialValue (leading : UInt8) (width : UTF8Width) : Nat :=
  match width with
  | .one => leading.toNat
  | .two => leading.toNat - 192
  | .three => leading.toNat - 224
  | .four => leading.toNat - 240

def continuationValue (byte : UInt8) : Option Nat :=
  if 128 ≤ byte.toNat ∧ byte.toNat ≤ 191 then
    some (byte.toNat - 128)
  else
    none

def decodeUTF8Value (input : SmallByteSlice) (width : UTF8Width) : Option Nat := do
  let initial := initialValue input.first width
  match width with
  | .one => pure initial
  | .two => do
    let byte1 ← input.byteAt 1
    let part1 ← continuationValue byte1
    pure (initial * 64 + part1)
  | .three => do
    let byte1 ← input.byteAt 1
    let byte2 ← input.byteAt 2
    let part1 ← continuationValue byte1
    let part2 ← continuationValue byte2
    pure (initial * 4096 + part1 * 64 + part2)
  | .four => do
    let byte1 ← input.byteAt 1
    let byte2 ← input.byteAt 2
    let byte3 ← input.byteAt 3
    let part1 ← continuationValue byte1
    let part2 ← continuationValue byte2
    let part3 ← continuationValue byte3
    pure (initial * 262144 + part1 * 4096 + part2 * 64 + part3)

abbrev IsUnicodeScalar (value : Nat) : Prop :=
  value ≤ 1114111 ∧ (value < 55296 ∨ 57343 < value)

structure UTF8ScalarResult (input : SmallByteSlice) where
  scalar : Nat
  width : UTF8Width
  scalarIsValid : IsUnicodeScalar scalar
  bytesAvailable : width.byteCount ≤ input.count

def scanUTF8Scalar (input : SmallByteSlice) : Option (UTF8ScalarResult input) := do
  if input.count == 0 then none
  let width ← leadingWidth input.first
  if enough : width.byteCount ≤ input.count then
    let scalar ← decodeUTF8Value input width
    if scalar < width.minimumScalar then none
    if valid : IsUnicodeScalar scalar then
      some ⟨scalar, width, valid, enough⟩
    else
      none
  else
    none

theorem unicodeEscapeResultReadsFiveBytes (input : SmallByteSlice) (result : UnicodeEscapeResult input) :
    5 ≤ input.count :=
  result.available

theorem unicodeEscapeResultIsOneUTF16CodeUnit (input : SmallByteSlice) (result : UnicodeEscapeResult input) :
    result.codeUnit.val < 65536 :=
  result.codeUnit.isLt

theorem utf8WidthIsOneThroughFour (width : UTF8Width) : 1 ≤ width.byteCount ∧ width.byteCount ≤ 4 := by
  cases width <;> decide

theorem utf8ResultReadsItsWidth (input : SmallByteSlice) (result : UTF8ScalarResult input) :
    result.width.byteCount ≤ input.count :=
  result.bytesAvailable

theorem utf8ResultIsUnicodeScalar (input : SmallByteSlice) (result : UTF8ScalarResult input) :
    IsUnicodeScalar result.scalar :=
  result.scalarIsValid

def encodeScan (scalar width : Nat) : UInt64 :=
  (scalar * 8 + width).toUInt64

@[export kswiftk_lean_scan_unicode_escape]
def scanUnicodeEscapeFrom (count first second third fourth fifth : UInt8) : UInt64 :=
  let input : SmallByteSlice := ⟨count.toNat, first, second, third, fourth, fifth⟩
  match scanUnicodeEscape input with
  | none => 0
  | some result => encodeScan result.codeUnit.val 5

@[export kswiftk_lean_scan_utf8_scalar]
def scanUTF8ScalarFrom (count first second third fourth fifth : UInt8) : UInt64 :=
  let input : SmallByteSlice := ⟨count.toNat, first, second, third, fourth, fifth⟩
  match scanUTF8Scalar input with
  | none => 0
  | some result => encodeScan result.scalar result.width.byteCount

end ParserProofs.Runtime.LexerByteScans

namespace ParserProofs.Runtime.LexerUnicodeEscape

structure Input where
  count : UInt8
  first : UInt8
  second : UInt8
  third : UInt8
  fourth : UInt8
  fifth : UInt8

structure Result where
  encoded : UInt32

-- @describe scalar ParserProofs.Runtime.LexerUnicodeEscape.run
def run (input : Input) : Result :=
  ⟨(ParserProofs.Runtime.LexerByteScans.scanUnicodeEscapeFrom
    input.count input.first input.second input.third input.fourth input.fifth).toUInt32⟩

end ParserProofs.Runtime.LexerUnicodeEscape

namespace ParserProofs.Runtime.LexerUTF8Scalar

structure Input where
  count : UInt8
  first : UInt8
  second : UInt8
  third : UInt8
  fourth : UInt8
  fifth : UInt8

structure Result where
  encoded : UInt32

-- @describe scalar ParserProofs.Runtime.LexerUTF8Scalar.run
def run (input : Input) : Result :=
  ⟨(ParserProofs.Runtime.LexerByteScans.scanUTF8ScalarFrom
    input.count input.first input.second input.third input.fourth input.fifth).toUInt32⟩

end ParserProofs.Runtime.LexerUTF8Scalar



namespace ParserProofs.Runtime.LexerTriviaFFI

open LexerTrivia

@[extern "kswiftk_lean_lexer_trivia_byte"]
opaque byteAt (base count index : USize) : UInt8

private def kindCode : Kind → UInt64
  | .stop => 0
  | .spaces => 1
  | .tabs => 2
  | .newline => 3
  | .shebang => 4
  | .lineComment => 5
  | .blockComment => 6

-- @describe borrowedByteScan ParserProofs.Runtime.LexerTriviaFFI.scanBytes ParserProofs.Runtime.LexerTriviaFFI.byteAt
@[export kswiftk_lean_lexer_trivia_scan]
def scanBytes (base count start : USize) : UInt64 :=
  scanWith (fun i => byteAt base count i.toUSize) count.toNat start.toNat fun kind endOffset =>
    (endOffset.toUInt64 <<< 3) ||| kindCode kind

end ParserProofs.Runtime.LexerTriviaFFI


set_option warningAsError true

namespace TypeArguments.FFI

def dropsSemicolonAtTopLevel (kind : Kind) (nested : Bool) : Bool :=
  kind == .semicolon && !nested

theorem dropsSemicolonAtTopLevelIff :
    dropsSemicolonAtTopLevel kind nested = true ↔ kind = .semicolon ∧ nested = false := by
  simp [dropsSemicolonAtTopLevel]

theorem keepsSemicolonWhenNested (nested : Bool) (isNested : nested = true) :
    dropsSemicolonAtTopLevel .semicolon nested = false := by
  simp [dropsSemicolonAtTopLevel, isNested]

def braceDepthStep (depth : Nat) : Kind → Nat
  | .openBrace => depth + 1
  | .closeBrace => depth - 1
  | _ => depth

theorem braceDepthStepOpens (depth : Nat) :
    braceDepthStep depth .openBrace = depth + 1 := by
  rfl

theorem braceDepthStepClosesAtZero :
    braceDepthStep 0 .closeBrace = 0 := by
  simp [braceDepthStep]

end TypeArguments.FFI

/-
Record-shaped source line-start index construction for the generated scan binding.
Input is the file bytes; output is the line-start offsets in the trailing array.
-/

namespace ParserProofs.Runtime.SourceLineStarts

structure Input where
  bytes : ByteArray

structure Result where
  starts : Array UInt64

-- @describe word ParserProofs.Runtime.SourceLineStarts.run
def run (input : Input) : Result :=
  ⟨(ParserProofs.SourcePositions.lineStarts input.bytes).map UInt64.ofNat⟩

end ParserProofs.Runtime.SourceLineStarts


namespace ParserProofs.Runtime.SourcePositionsFFI

open ParserProofs.SourcePositions

@[extern "kswiftk_lean_source_read_line_start"]
opaque readLineStart (context index : USize) : USize

-- @describe borrowedQueryScan ParserProofs.Runtime.SourcePositionsFFI.computeWindow ParserProofs.Runtime.SourcePositionsFFI.readLineStart
@[export kswiftk_lean_source_compute_window]
def computeWindow (context count fileSize : USize) (coordinate character : Int) (byLine : Bool) : Window :=
  let start := fun index => (readLineStart context (USize.ofNat index)).toNat
  if byLine then windowAtLine start count.toNat fileSize.toNat coordinate character
  else prefixAtOffset start count.toNat fileSize.toNat coordinate

end ParserProofs.Runtime.SourcePositionsFFI

namespace ParserProofs.Runtime.SourceColumnFFI

open ParserProofs.SourcePositions

structure Input where
  bytes : ByteArray
  character : UInt64
  toUTF8 : Bool

structure Result where
  valid : Bool
  column : UInt64

-- @describe word ParserProofs.Runtime.SourceColumnFFI.run
def run (input : Input) : Result :=
  match String.fromUTF8? input.bytes with
  | none => ⟨false, 0⟩
  | some text =>
    let column := if input.toUTF8 then utf8ColumnFrom text 0 input.character.toInt64.toInt.toNat
      else utf16Column text.toList
    ⟨true, column.toUInt64⟩

end ParserProofs.Runtime.SourceColumnFFI


set_option warningAsError true

namespace TypeArguments.FFI

def topLevelSemicolonSpanEnd (input : Input) (index depth : Nat) : Nat → Nat
  | 0 => index
  | fuel + 1 =>
    let kind := (input.get index).kind
    if dropsSemicolonAtTopLevel kind (depth != 0) then index
    else topLevelSemicolonSpanEnd input (index + 1) (braceDepthStep depth kind) fuel

def retainedTopLevelSemicolonIndices (input : Input) (index depth : Nat) : Nat → List Nat
  | 0 => []
  | fuel + 1 =>
    let kind := (input.get index).kind
    if dropsSemicolonAtTopLevel kind (depth != 0) then
      retainedTopLevelSemicolonIndices input (index + 1) 0 fuel
    else index :: retainedTopLevelSemicolonIndices input (index + 1) (braceDepthStep depth kind) fuel

theorem topLevelSemicolonSpanEndStopsAtCurrent
    (drop : dropsSemicolonAtTopLevel (input.get index).kind (depth != 0) = true) :
    topLevelSemicolonSpanEnd input index depth (fuel + 1) = index := by
  simp [topLevelSemicolonSpanEnd, drop]

theorem topLevelSemicolonSpanEndAdvancesOverRetainedToken
    (keep : dropsSemicolonAtTopLevel (input.get index).kind (depth != 0) = false) :
    topLevelSemicolonSpanEnd input index depth (fuel + 1) =
      topLevelSemicolonSpanEnd input (index + 1) (braceDepthStep depth (input.get index).kind) fuel := by
  simp [topLevelSemicolonSpanEnd, keep]

theorem topLevelSemicolonSpanEndAtOrAfterStart :
    index ≤ topLevelSemicolonSpanEnd input index depth fuel := by
  induction fuel generalizing index depth with
  | zero => exact Nat.le_refl _
  | succ fuel ih =>
    rw [topLevelSemicolonSpanEnd]
    split
    · exact Nat.le_refl _
    · exact Nat.le_trans (Nat.le_succ _) ih

theorem topLevelSemicolonSpanEndWithinBudget :
    topLevelSemicolonSpanEnd input index depth fuel ≤ index + fuel := by
  induction fuel generalizing index depth with
  | zero => simp [topLevelSemicolonSpanEnd]
  | succ fuel ih =>
    rw [topLevelSemicolonSpanEnd]
    split
    · omega
    · have bound := ih (index := index + 1) (depth := braceDepthStep depth (input.get index).kind)
      omega

theorem topLevelSemicolonSpanEndAdvancesPastRetainedToken
    (keep : dropsSemicolonAtTopLevel (input.get index).kind (depth != 0) = false) :
    index < topLevelSemicolonSpanEnd input index depth (fuel + 1) := by
  rw [topLevelSemicolonSpanEndAdvancesOverRetainedToken keep]
  exact Nat.lt_of_lt_of_le (Nat.lt_succ_self index) topLevelSemicolonSpanEndAtOrAfterStart

theorem retainedTopLevelSemicolonIndicesInOrder :
    (retainedTopLevelSemicolonIndices input index depth fuel).Sublist (List.range' index fuel) := by
  induction fuel generalizing index depth with
  | zero => exact .slnil
  | succ fuel ih =>
    rw [List.range'_succ, retainedTopLevelSemicolonIndices]
    split
    · exact .cons _ ih
    · exact .cons_cons _ ih

theorem topLevelSemicolonSpanReplaysFilter :
    let stop := topLevelSemicolonSpanEnd input index depth fuel
    retainedTopLevelSemicolonIndices input index depth fuel =
      List.range' index (stop - index) ++
        retainedTopLevelSemicolonIndices input (stop + 1) 0 (fuel - (stop - index + 1)) := by
  induction fuel generalizing index depth with
  | zero => simp [topLevelSemicolonSpanEnd, retainedTopLevelSemicolonIndices]
  | succ fuel ih =>
    simp only [topLevelSemicolonSpanEnd, retainedTopLevelSemicolonIndices]
    split
    · simp
    · let kind := (input.get index).kind
      let stop := topLevelSemicolonSpanEnd input (index + 1) (braceDepthStep depth kind) fuel
      change index :: retainedTopLevelSemicolonIndices input (index + 1) (braceDepthStep depth kind) fuel =
        List.range' index (stop - index) ++
          retainedTopLevelSemicolonIndices input (stop + 1) 0 (fuel + 1 - (stop - index + 1))
      have after : index + 1 ≤ stop := topLevelSemicolonSpanEndAtOrAfterStart
      have span : stop - index = stop - (index + 1) + 1 := by omega
      rw [span, List.range'_succ, List.cons_append]
      have remaining : fuel + 1 - (stop - (index + 1) + 1 + 1) =
          fuel - (stop - (index + 1) + 1) := by omega
      rw [remaining]
      exact congrArg (List.cons index) (ih (index := index + 1) (depth := braceDepthStep depth kind))

/-- End of the span starting at `start` up to the next semicolon at brace
depth zero, encoded as `end + 1`. -/
-- @describe borrowedTokenScan TypeArguments.FFI.topLevelSemicolonSpanFFI
@[export kswiftk_lean_top_level_semicolon_span]
def topLevelSemicolonSpanFFI (context count start : USize) : IO UInt64 :=
  let input := callbackInput context count
  pure ((topLevelSemicolonSpanEnd input start.toNat 0 (input.count - start.toNat)).toUInt64 + 1)

end TypeArguments.FFI

/-
Record-shaped unclosed-statement-delimiter scan for the generated scan binding.
-/

namespace ParserProofs.Runtime.UnclosedStatementDelimiter

open ParserProofs

structure Input where
  words : Array UInt64

structure Result where
  unclosed : UInt64

-- @describe word ParserProofs.Runtime.UnclosedStatementDelimiter.run
def run (input : Input) : Result :=
  ⟨if usdScanWords (input.words.toList.map (·.toNat)) then 1 else 0⟩

end ParserProofs.Runtime.UnclosedStatementDelimiter
