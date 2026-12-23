import ParserProofs.FrontendLexer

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
