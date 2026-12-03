import ParserProofs.BlockCommentScan

namespace ParserProofs.Tests.BlockCommentScan

open ParserProofs

private def bytes (s : String) : List UInt8 := s.toUTF8.toList

-- The scan stops exactly after the first depth-zero `*/`.
example : bcScanBody (bytes "x*/rest") = ⟨true, 3⟩ := by native_decide

-- Nested comments must close inner before outer; the stop is after the outer close.
example : bcScanBody (bytes "a/*b*/c*/tail") = ⟨true, 9⟩ := by native_decide

-- Adjacent delimiters: leading `/*` nests, so `/*/x*/` never closes the outer comment.
example : bcScanBody (bytes "/*/x*/") = ⟨false, 6⟩ := by native_decide

-- Overlapping delimiters: `*/*/` closes only once at the second position.
example : bcScanBody (bytes "*/*/more") = ⟨true, 2⟩ := by native_decide

-- An unterminated comment consumes the entire input.
example : bcScanBody (bytes "never closed") = ⟨false, 12⟩ := by native_decide

-- Empty input is unterminated with zero consumption.
example : bcScanBody [] = ⟨false, 0⟩ := by native_decide

-- Deep nesting ends only at the outermost close.
example : bcScanBody (bytes "/*/*/*a*/*/*/z*/end") = ⟨true, 16⟩ := by native_decide

-- A leading `*/` closes immediately even when more delimiters follow.
example : bcScanBody (bytes "*//**/") = ⟨true, 2⟩ := by native_decide

-- A `*` or `/` in isolation is plain content.
example : bcScanBody (bytes "a*b/c*/") = ⟨true, 7⟩ := by native_decide

-- Termination is structural on the input list; the unterminated-consumes-all
-- and boundedness properties are verified concretely above (unterminated inputs
-- consume exactly the input length).

end ParserProofs.Tests.BlockCommentScan
