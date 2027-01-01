import ParserProofs.FrontendLexer
import ParserProofs.LiteralScanAndTemplatePlans
import ParserProofs.Runtime.FrontendLexerRuntime
import ParserProofs.Runtime.FrontendLiteralsRuntime
import ParserProofs.Runtime.TypeArgumentsFFI
import ParserProofs.StringLexicalPlans

section

/- Original test module: LexerCases. -/

section

open ParserProofs.Runtime.SourceColumnFFI

#guard (run ⟨"a😀".toUTF8, 0, false⟩).column == 3
#guard (run ⟨"a😀".toUTF8, 2, true⟩).column == 5
#guard (run ⟨"a😀".toUTF8, 0xffffffffffffffff, true⟩).column == 0
#guard (run ⟨"a\nb".toUTF8, 8, true⟩).column == 1
#guard !(run ⟨ByteArray.mk #[0xff], 0, false⟩).valid

end

section

/- Original module: LexerBoundaryCases. -/

namespace ParserProofs.Tests.LineCommentScan

private def scan (source : String) (offset : Nat) : LexerTrivia.Scan :=
  let bytes := source.toUTF8.toList
  LexerTrivia.scan (fun i => bytes.getD i 0) bytes.length offset

-- Comment and shebang leave the line break for the existing newline scanner.
#guard decide ((scan "//a\rx" 0).kind = .lineComment)
#guard (scan "//a\rx" 0).endOffset == 3
#guard (scan "//a\rx" 3).endOffset == 4
#guard (scan "//a\nx" 0).endOffset == 3
#guard (scan "//a\nx" 3).endOffset == 4
#guard (scan "//a\r\nx" 0).endOffset == 3
#guard decide ((scan "//a\r\nx" 3).kind = .newline)
#guard (scan "//a\r\nx" 3).endOffset == 5
#guard decide ((scan "#!a\rx" 0).kind = .shebang)
#guard (scan "#!a\rx" 0).endOffset == 3
#guard (scan "#!a\nx" 0).endOffset == 3
#guard (scan "#!a\r\nx" 0).endOffset == 3
#guard (scan "#!a\r\nx" 3).endOffset == 5
#guard (scan "//a" 0).endOffset == 3
#guard (scan "#!a" 0).endOffset == 3
#guard decide ((scan "//a" 3).kind = .stop)

end ParserProofs.Tests.LineCommentScan

namespace ParserProofs.Tests.BlockCommentScan

open ParserProofs

private def bytes (s : String) : List UInt8 := s.toUTF8.toList

-- The scan stops exactly after the first depth-zero `*/`.
example : bcScanBody (bytes "x*/rest") = ⟨true, 3⟩ := by decide +kernel

-- Nested comments must close inner before outer; the stop is after the outer close.
example : bcScanBody (bytes "a/*b*/c*/tail") = ⟨true, 9⟩ := by decide +kernel

-- Adjacent delimiters: leading `/*` nests, so `/*/x*/` never closes the outer comment.
example : bcScanBody (bytes "/*/x*/") = ⟨false, 6⟩ := by decide +kernel

-- Overlapping delimiters: `*/*/` closes only once at the second position.
example : bcScanBody (bytes "*/*/more") = ⟨true, 2⟩ := by decide +kernel

-- An unterminated comment consumes the entire input.
example : bcScanBody (bytes "never closed") = ⟨false, 12⟩ := by decide +kernel

-- Empty input is unterminated with zero consumption.
example : bcScanBody [] = ⟨false, 0⟩ := by decide

-- Deep nesting ends only at the outermost close.
example : bcScanBody (bytes "/*/*/*a*/*/*/z*/end") = ⟨true, 16⟩ := by decide +kernel

-- A leading `*/` closes immediately even when more delimiters follow.
example : bcScanBody (bytes "*//**/") = ⟨true, 2⟩ := by decide +kernel

-- A `*` or `/` in isolation is plain content.
example : bcScanBody (bytes "a*b/c*/") = ⟨true, 7⟩ := by decide +kernel

-- Termination is structural on the input list; the unterminated-consumes-all
-- and boundedness properties are verified concretely above (unterminated inputs
-- consume exactly the input length).

end ParserProofs.Tests.BlockCommentScan

namespace ParserProofs

#guard decide (usdScanWords [] = false)
#guard decide (usdScanWords [usdLParen, usdRParen] = false)
#guard decide (usdScanWords [usdLParen] = true)
#guard decide (usdScanWords [usdLBracket] = true)
#guard decide (usdScanWords [usdLBrace] = true)
#guard decide (usdScanWords [usdTemplateStart] = true)
#guard decide (usdScanWords [usdTemplateStart, usdTemplateEnd] = false)
#guard decide (usdScanWords [usdRParen, usdRBracket, usdRBrace, usdTemplateEnd] = false)
#guard decide (usdScanWords [usdLessThan, usdGreaterThan] = false)
#guard decide (usdScanWords [usdLessThan, usdLParen, usdGreaterThan] = true)
#guard decide (usdScanWords [usdLParen, usdLBrace, usdRBrace, usdRParen] = false)

theorem usd_template_close_position_consumes_full_input :
    usdScanWords [usdTemplateStart, 0, usdTemplateEnd] = false := by
  decide

end ParserProofs

end

section

/- Original module: NumericLiteralScan. -/

namespace ParserProofs.Tests.NumericLiteralScan

open ParserProofs.NumericLiteralScan

private def inputOf (bytes : List Nat) : ByteInput :=
  ⟨bytes.length, fun i => bytes.getD i 0⟩

private def scan (bytes : List Nat) : NumericKind × Nat × List NumDiag :=
  scanNumericLiteral (inputOf bytes) 0 0

private def ascii (c : Char) : Nat := c.toNat

-- Concrete scans: suffix classification.

example : scan [ascii '4', ascii '2'] = (.intLiteral, 2, []) := by decide

example : scan [ascii '4', ascii '2', ascii 'L'] = (.longLiteral, 3, []) := by decide

example : scan [ascii '4', ascii '2', ascii 'l'] =
    (.longLiteral, 3, [{ code := 3, variant := 5, rangeStart := 2, rangeEnd := 3 }]) := by decide

example : scan [ascii '4', ascii '2', ascii 'u'] = (.uintLiteral, 3, []) := by decide

example : scan [ascii '4', ascii '2', ascii 'U', ascii 'L'] = (.ulongLiteral, 4, []) := by decide

example : scan [ascii '4', ascii '2', ascii 'u', ascii 'l'] =
    (.ulongLiteral, 4, [{ code := 3, variant := 3, rangeStart := 3, rangeEnd := 4 }]) := by decide

example : scan [ascii '4', ascii '.', ascii '5'] = (.doubleLiteral, 3, []) := by decide

example : scan [ascii '4', ascii '.', ascii '5', ascii 'f'] = (.floatLiteral, 4, []) := by decide

example : scan [ascii '1', ascii 'e', ascii '5'] = (.doubleLiteral, 3, []) := by decide

example : scan [ascii '1', ascii 'e', ascii '+', ascii '5'] = (.doubleLiteral, 4, []) := by decide

-- Prefixed literals.

example : scan [ascii '0', ascii 'x', ascii '1', ascii 'F'] = (.intLiteral, 4, []) := by decide

example : scan [ascii '0', ascii 'x', ascii '1', ascii 'F', ascii 'L'] = (.longLiteral, 5, []) := by decide

example : scan [ascii '0', ascii 'b', ascii '1', ascii '0', ascii '1'] = (.intLiteral, 5, []) := by decide

example : scan [ascii '0', ascii 'x', ascii '1', ascii 'f'] =
    (.intLiteral, 4, []) := by decide

example : scan [ascii '0', ascii 'x', ascii '1', ascii 'G', ascii 'f'] = (.intLiteral, 3, []) := by decide

example : scan [ascii '0', ascii 'b', ascii '1', ascii '0', ascii '1', ascii 'f'] =
    (.floatLiteral, 6, [{ code := 3, variant := 6, rangeStart := 5, rangeEnd := 6 }]) := by decide

example : scan [ascii '0', ascii 'o', ascii '1', ascii '7'] =
    (.intLiteral, 4, [{ code := 3, variant := 11, rangeStart := 0, rangeEnd := 2 }]) := by decide

-- Diagnostics.

example : scan [ascii '0', ascii '0', ascii '7'] =
    (.intLiteral, 3, [{ code := 5, variant := 1, rangeStart := 0, rangeEnd := 3 }]) := by decide

example : scan [ascii '1', ascii '_', ascii '0', ascii '0', ascii '0'] = (.intLiteral, 5, []) := by decide

example : scan [ascii '1', ascii '_'] =
    (.intLiteral, 2, [{ code := 6, variant := 10, rangeStart := 1, rangeEnd := 2 }]) := by decide

example : scan [ascii '2', ascii '.', ascii '5', ascii 'u'] =
    (.uintLiteral, 4, [{ code := 3, variant := 2, rangeStart := 3, rangeEnd := 4 }]) := by decide

example : scan [ascii '5', ascii 'd'] =
    (.doubleLiteral, 2, [{ code := 3, variant := 7, rangeStart := 1, rangeEnd := 2 }]) := by decide

example : scan [ascii '1', ascii 'e'] =
    (.doubleLiteral, 2, [{ code := 3, variant := 9, rangeStart := 0, rangeEnd := 2 }]) := by decide

-- A dot not followed by a digit is not part of the literal.

example : scan [ascii '4', ascii '.'] = (.intLiteral, 1, []) := by decide

-- Preserve the public cursor/fuel contract and complete numeric-literal results.
#guard ParserProofs.NumericLiteralScan.numScanOctalRun (inputOf [49, 95, 55]) 0 0 == 0
#guard ParserProofs.NumericLiteralScan.numScanOctalRun (inputOf [49, 95, 55]) 0 2 == 2
#guard ParserProofs.NumericLiteralScan.numScanOctalRun (inputOf [49, 95, 55]) 1 10 == 3
#guard ParserProofs.NumericLiteralScan.numScanOctalRun (inputOf [49, 95, 55]) 3 10 == 3
#guard ParserProofs.NumericLiteralScan.numScanOctalRun (inputOf [49, 95, 55]) 100 10 == 100
#guard ParserProofs.NumericLiteralScan.numScanOctalRun (inputOf [49, 95, 56, 55]) 0 10 == 2
#guard ParserProofs.NumericLiteralScan.numScanOctalRun (inputOf [256 + 49]) 0 1 == 0

example : scan [ascii '0', ascii 'O', ascii '1', ascii '_', ascii '7', ascii 'L'] =
    (.longLiteral, 6, [{ code := 3, variant := 11, rangeStart := 0, rangeEnd := 2 }]) := by decide
example : scan [ascii '1', ascii '_', ascii '2', ascii '.', ascii '3', ascii '_', ascii '4',
    ascii 'e', ascii '-', ascii '5'] = (.doubleLiteral, 10, []) := by decide

end ParserProofs.Tests.NumericLiteralScan

end

section

/- Original module: StringBodyScan. -/

namespace ParserProofs

private def events (bytes : Array UInt8) (classify : UInt8 → UInt32 := UInt8.toUInt32) : List SBEvent :=
  sbScanBody (fun i => bytes[i]!) (fun i => classify bytes[i]!) bytes.size

example : events #[0x61, 0x22] = [(0, 0, 1), (1, 1, 2)] := by decide +kernel
example : events #[0x5C, 0x22, 0x22] = [(2, 0, 2), (0, 0, 2), (1, 2, 3)] := by decide +kernel
example : events #[0x61, 0x0A, 0x62, 0x22] = [(4, 1, 2), (0, 0, 3), (1, 3, 4)] := by decide +kernel
example : events #[0x61, 0x62] = [(0, 0, 2), (7, 2, 2)] := by decide +kernel
example : events #[] = [(7, 0, 0)] := by decide +kernel
example : events #[0x61, 0x24, 0x7B] = [(0, 0, 1), (5, 1, 3)] := by decide +kernel
example : events #[0x24, 0x61, 0x32, 0x21] = [(6, 0, 3)] := by decide +kernel
example : events #[0x24, 0x60, 0x61] = [(6, 0, 1)] := by decide +kernel
example : events #[0x24, 0x24, 0x22] = [(0, 0, 2), (1, 2, 3)] := by decide +kernel
example : events #[0x24, 0xC3, 0xA9, 0x32] (fun b => if b == 0xC3 then 0x6000E9 else b.toUInt32) =
    [(6, 0, 4)] := by decide +kernel
example : events #[0x24, 0xC3, 0xA9, 0x22] = [(0, 0, 3), (1, 3, 4)] := by decide +kernel
example : events #[0x5C, 0x75, 0x30, 0x30, 0x34, 0x31, 0x22] =
    [(2, 0, 6), (0, 0, 6), (1, 6, 7)] := by decide +kernel
example : events #[0x5C, 0x75, 0x22, 0x61, 0x62, 0x63, 0x22] = [(3, 0, 6), (1, 6, 7)] := by decide +kernel
example : events #[0x5C, 0x75, 0x22] = [(3, 0, 2), (1, 2, 3)] := by decide +kernel
example : events #[0x5C] = [(2, 0, 1), (0, 0, 1), (7, 1, 1)] := by decide +kernel
example : events #[0x22] = [(1, 0, 1)] := by decide +kernel
example : events #[0x5C, 0x5C, 0x22] = [(2, 0, 2), (0, 0, 2), (1, 2, 3)] := by decide +kernel

end ParserProofs

end

section

/- Original module: TemplateIdentifier. -/

namespace TemplateIdentifier

theorem asciiRules (scalar : UInt32) (ascii : scalar < 0x80) (isStart : Bool) :
    accepts scalar isStart =
      ((0x41 ≤ scalar && scalar ≤ 0x5A) || (0x61 ≤ scalar && scalar ≤ 0x7A) ||
        scalar == 0x5F || (!isStart && 0x30 ≤ scalar && scalar ≤ 0x39)) := by
  have allAscii : ∀ (n : Fin 128) (s : Bool),
      accepts (UInt32.ofNat n.val) s =
        ((0x41 ≤ UInt32.ofNat n.val && UInt32.ofNat n.val ≤ 0x5A) ||
         (0x61 ≤ UInt32.ofNat n.val && UInt32.ofNat n.val ≤ 0x7A) ||
          UInt32.ofNat n.val == 0x5F ||
          (!s && 0x30 ≤ UInt32.ofNat n.val && UInt32.ofNat n.val ≤ 0x39)) := by
    decide
  have hlt : scalar.toNat < 128 := ascii
  have h := allAscii ⟨scalar.toNat, hlt⟩ isStart
  simpa [UInt32.ofNat_toNat] using h

end TemplateIdentifier

end

section

/-! ## MultiDollarScan -/


namespace ParserProofs.Tests.MultiDollarScan

open ParserProofs.Runtime.MultiDollarScan

example : (run ⟨3, 2, 0⟩).kind = .literal := by decide
example : (run ⟨2, 2, 0⟩).kind = .expression := by decide
example : (run ⟨2, 5, 1⟩).kind = .simpleName := by decide
example : (run ⟨2, 5, 2⟩).kind = .simpleName := by decide
example : (run ⟨2, 5, 255⟩).kind = .literal := by decide
example : (run ⟨0, 5, 0⟩).kind = .literal := by decide

end ParserProofs.Tests.MultiDollarScan

end

section

/-! ## LongBranchLiteralScan -/

open ParserProofs.Runtime.LongBranchLiteralScan

#guard (run ⟨#[], 0⟩).valid
#guard (run ⟨#[], 0⟩).indices.isEmpty
#guard !(run ⟨#[0], 2⟩).valid
#guard !(run ⟨#[4], 0⟩).valid
#guard (run ⟨#[0, 2, 1], 3⟩).indices == #[1]
#guard (run ⟨#[0, 2, 3], 3⟩).indices.isEmpty
#guard (run ⟨#[0, 2, 3], 2⟩).indices == #[1]

end

end

section

/- Original test module: LexerByteScans. -/


namespace ParserProofs.Tests.LexerByteScans

open ParserProofs.Runtime.LexerByteScans

def slice (count first second third fourth fifth : Nat) : SmallByteSlice :=
  ⟨count, first.toUInt8, second.toUInt8, third.toUInt8, fourth.toUInt8, fifth.toUInt8⟩

example : (scanUnicodeEscape (slice 4 117 48 48 52 49)).isNone = true := by decide

example : (scanUnicodeEscape (slice 5 117 48 48 71 49)).isNone = true := by decide

example :
    (scanUnicodeEscape (slice 5 117 68 56 48 48)).map (fun result => result.codeUnit.val) = some 55296 := by
  decide

example :
    (scanUnicodeEscape (slice 5 117 70 70 70 70)).map (fun result => result.codeUnit.val) = some 65535 := by
  decide

example :
    (scanUTF8Scalar (slice 3 226 130 172 0 0)).map
      (fun result => (result.scalar, result.width.byteCount)) = some (8364, 3) := by
  decide

example :
    (scanUTF8Scalar (slice 4 240 159 152 128 0)).map
      (fun result => (result.scalar, result.width.byteCount)) = some (128512, 4) := by
  decide

example : (scanUTF8Scalar (slice 3 237 160 128 0 0)).isNone = true := by decide

example : (scanUTF8Scalar (slice 3 224 128 128 0 0)).isNone = true := by decide

example : (scanUTF8Scalar (slice 3 226 130 40 0 0)).isNone = true := by decide

example : (scanUTF8Scalar (slice 4 244 144 128 128 0)).isNone = true := by decide

end ParserProofs.Tests.LexerByteScans

namespace ParserProofs.Tests.LexerByteScansScalar

open ParserProofs.Runtime.LexerByteScans

example (input : ParserProofs.Runtime.LexerUnicodeEscape.Input) :
    (ParserProofs.Runtime.LexerUnicodeEscape.run input).encoded.toNat =
      (scanUnicodeEscapeFrom input.count input.first input.second input.third input.fourth input.fifth).toNat := by
  apply Nat.mod_eq_of_lt
  unfold scanUnicodeEscapeFrom
  dsimp only
  split
  · decide
  · rename_i result _
    have bound := result.codeUnit.isLt
    change (result.codeUnit.val * 8 + 5) % (2 ^ 64) < 2 ^ 32
    omega

example (input : ParserProofs.Runtime.LexerUTF8Scalar.Input) :
    (ParserProofs.Runtime.LexerUTF8Scalar.run input).encoded.toNat =
      (scanUTF8ScalarFrom input.count input.first input.second input.third input.fourth input.fifth).toNat := by
  apply Nat.mod_eq_of_lt
  unfold scanUTF8ScalarFrom
  dsimp only
  split
  · decide
  · rename_i result _
    have scalarBound := result.scalarIsValid.1
    have widthBound := (utf8WidthIsOneThroughFour result.width).2
    change (result.scalar * 8 + result.width.byteCount) % (2 ^ 64) < 2 ^ 32
    omega

end ParserProofs.Tests.LexerByteScansScalar

end

section

/- Original test module: KotlinStringEscapeDecoding. -/


namespace ParserProofs.Tests.KotlinStringEscapeDecoding

open ParserProofs.KotlinStringEscapeDecoding

example : decode ⟨#[0x5C, 0x75, 0x44, 0x38, 0x30, 0x30, 0x5C, 0x75, 0x44, 0x43, 0x30, 0x30]⟩ =
    #[⟨0, 12, some 0x10000⟩] := by decide +kernel

example : decode ⟨#[0x5C, 0x75, 0x44, 0x38, 0x30, 0x30, 0x5C, 0x75, 0x44, 0x38, 0x30, 0x30]⟩ =
    #[⟨0, 6, some 0xD800⟩, ⟨6, 12, some 0xD800⟩] := by decide +kernel

example : decode ⟨#[0x5C, 0x75, 0x30, 0x5C, 0x6E, 0x5C]⟩ =
    #[⟨3, 5, some 0x0A⟩] := by decide +kernel

end ParserProofs.Tests.KotlinStringEscapeDecoding

end
