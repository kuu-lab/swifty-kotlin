import ParserProofs.ObjectAccessorScan

namespace ParserProofs.Tests

open ParserProofs

-- Simple `get() = x`: name(0) get(1) lParen(5) rParen(6) assign(7).
example : oaScan [0, 1, 5, 6, 7] 1 false = 2 := by native_decide

-- set with brace body.
example : oaScan [0, 2, 5, 0, 6, 8] 1 false = 2 := by native_decide

-- get preceded by a binary operator (word 256+x) is a use, not a declaration.
example : oaScan [0, 256, 1, 5, 6, 7] 1 false = 0 := by native_decide

-- get preceded by `!` is skipped.
example : oaScan [0, 12, 1, 5, 6, 7] 1 false = 0 := by native_decide

-- get inside parens is not at top level.
example : oaScan [5, 1, 5, 6, 7, 6, 0] 1 false = 0 := by native_decide

-- get inside braces is not at top level.
example : oaScan [8, 1, 5, 6, 7, 9] 1 false = 0 := by native_decide

-- Nested balanced parens in the parameter list.
example : oaScan [0, 1, 5, 5, 6, 6, 7] 1 false = 2 := by native_decide

-- Unbalanced parens: candidate fails, no later candidate.
example : oaScan [0, 1, 5, 6] 1 false = 0 := by native_decide

-- EOF after close paren: incomplete header.
example : oaScan [0, 1, 5, 6] 1 false = 0 := by native_decide
example : oaScan [0, 1, 5, 6] 1 true = 2 := by native_decide

-- No assign/brace body start: not an accessor.
example : oaScan [0, 1, 5, 6, 0] 1 false = 0 := by native_decide

-- Candidates before startIdx are ignored.
example : oaScan [0, 1, 5, 6, 7, 1, 5, 6, 7] 6 false = 6 := by native_decide

-- Depth priming: tokens before startIdx still affect the depth test —
-- here the second get is inside the brace opened before it.
example : oaScan [8, 1, 5, 6, 7] 2 false = 0 := by native_decide

-- Later valid candidate wins when the first is dotted... here a use preceded
-- by continuation operator then a real accessor.
example : oaScan [256, 1, 5, 6, 7, 0, 1, 5, 6, 7] 1 false = 7 := by native_decide

end ParserProofs.Tests
