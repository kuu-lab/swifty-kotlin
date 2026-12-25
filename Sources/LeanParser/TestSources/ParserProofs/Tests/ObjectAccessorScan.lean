import ParserProofs.ObjectAccessorScan

namespace ParserProofs.Tests

open ParserProofs

-- Simple `get() = x`: name(0) get(1) lParen(5) rParen(6) assign(7).
example : oaScan [0, 1, 5, 6, 7] 1 false = 2 := by decide

-- set with brace body.
example : oaScan [0, 2, 5, 0, 6, 8] 1 false = 2 := by decide

-- get preceded by a binary operator (word 256+x) is a use, not a declaration.
example : oaScan [0, 256, 1, 5, 6, 7] 1 false = 0 := by decide

-- get preceded by `!` is skipped.
example : oaScan [0, 12, 1, 5, 6, 7] 1 false = 0 := by decide

-- get inside parens is not at top level.
example : oaScan [5, 1, 5, 6, 7, 6, 0] 1 false = 0 := by decide

-- get inside braces is not at top level.
example : oaScan [8, 1, 5, 6, 7, 9] 1 false = 0 := by decide

-- Nested balanced parens in the parameter list.
example : oaScan [0, 1, 5, 5, 6, 6, 7] 1 false = 2 := by decide

-- Unbalanced parens: candidate fails, no later candidate.
example : oaScan [0, 1, 5, 6] 1 false = 0 := by decide

-- EOF after close paren: incomplete header.
example : oaScan [0, 1, 5, 6] 1 false = 0 := by decide
example : oaScan [0, 1, 5, 6] 1 true = 2 := by decide

-- No assign/brace body start: not an accessor.
example : oaScan [0, 1, 5, 6, 0] 1 false = 0 := by decide

-- Candidates before startIdx are ignored.
example : oaScan [0, 1, 5, 6, 7, 1, 5, 6, 7] 6 false = 6 := by decide

-- Depth priming: tokens before startIdx still affect the depth test —
-- here the second get is inside the brace opened before it.
example : oaScan [8, 1, 5, 6, 7] 2 false = 0 := by decide

-- Later valid candidate wins when the first is dotted... here a use preceded
-- by continuation operator then a real accessor.
example : oaScan [256, 1, 5, 6, 7, 0, 1, 5, 6, 7] 1 false = 7 := by decide

end ParserProofs.Tests

namespace ParserProofs.Tests

example : planObjectLiteralProperty [0, 15, 0] = {} := by native_decide

example : planObjectLiteralProperty [15, 0, 5, 0, 6, 16, 0, 1, 5, 6, 7] =
    { declarationPosition := 6, useDeclarationBuilder := true } := by native_decide

example : planObjectLiteralProperty [16, 17, 0, 18, 0] =
    { declarationPosition := 1, useDeclarationBuilder := true } := by native_decide

example : planObjectLiteralProperty [16, 0, 273, 0, 19, 0, 18, 275, 0, 20, 0] =
    { declarationPosition := 1, useDeclarationBuilder := true } := by native_decide

example : planObjectLiteralProperty [16, 0, 273, 0, 19, 0, 18, 20, 0] =
    { declarationPosition := 1 } := by native_decide

example : planObjectLiteralProperty [16, 5, 0, 19, 0, 6, 20, 0] =
    { declarationPosition := 1 } := by native_decide

example : planObjectLiteralProperty [16, 0, 20, 0, 19, 0, 1, 5, 6, 7, 0] =
    { declarationPosition := 1, suffixCandidates := [.accessors 7] } := by native_decide

example : planObjectLiteralProperty [16, 0, 21, 0, 5, 1, 5, 6, 7, 6] =
    { declarationPosition := 1, suffixCandidates := [.delegate 3] } := by native_decide

example : planObjectLiteralProperty [16, 0, 21, 0, 1, 5, 6, 7, 0] =
    { declarationPosition := 1, suffixCandidates := [.accessors 5, .delegate 3] } := by native_decide

example : planObjectLiteralProperty [16, 0, 20, 0, 1, 5, 6, 7, 0, 2, 5, 0, 6, 8, 9] =
    { declarationPosition := 1, suffixCandidates := [.accessors 5, .accessors 10] } := by native_decide

example : planObjectLiteralProperty [16, 0, 20, 0, 5, 21, 7, 0, 6, 21, 0] =
    { declarationPosition := 1, suffixCandidates := [.delegate 10] } := by native_decide

example : planObjectLiteralProperty [16, 0, 7, 0, 19, 21, 5, 6] =
    { declarationPosition := 1 } := by native_decide

end ParserProofs.Tests
