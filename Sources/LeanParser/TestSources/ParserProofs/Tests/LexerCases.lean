import ParserProofs.Runtime.FrontendLexerRuntime
import ParserProofs.Runtime.TypeArgumentsFFI
import ParserProofs.Runtime.FrontendLiteralsRuntime
import ParserProofs.FrontendLexer
import ParserProofs.LiteralScanAndTemplatePlans
import ParserProofs.StringLexicalPlans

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

#eval decide (usdScanWords [] = false)
#eval decide (usdScanWords [usdLParen, usdRParen] = false)
#eval decide (usdScanWords [usdLParen] = true)
#eval decide (usdScanWords [usdLBracket] = true)
#eval decide (usdScanWords [usdLBrace] = true)
#eval decide (usdScanWords [usdTemplateStart] = true)
#eval decide (usdScanWords [usdTemplateStart, usdTemplateEnd] = false)
#eval decide (usdScanWords [usdRParen, usdRBracket, usdRBrace, usdTemplateEnd] = false)
#eval decide (usdScanWords [usdLessThan, usdGreaterThan] = false)
#eval decide (usdScanWords [usdLessThan, usdLParen, usdGreaterThan] = true)
#eval decide (usdScanWords [usdLParen, usdLBrace, usdRBrace, usdRParen] = false)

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

set_option warningAsError true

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
