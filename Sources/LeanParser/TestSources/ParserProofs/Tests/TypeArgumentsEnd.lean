import ParserProofs.TypeArgumentsEnd
import ParserProofs.Runtime.TypeArgumentsFFI

namespace ParserProofs.Tests

open ParserProofs

-- Simple `<T>`: scan starts after `<`; positions are absolute 1-based here,
-- the result is the index just past the closing `>`.
example : taScan [0, 2] 1 = 3 := by decide

-- Nested generics `<List<T>>`: inner angle brackets count.
example : taScan [0, 1, 0, 2, 2] 1 = 6 := by decide

-- Incomplete input yields 0.
example : taScan [0, 1, 0] 1 = 0 := by decide
example : taScan [] 1 = 0 := by decide

-- Angle brackets inside parentheses are ignored: `<(a > b)>` ends at the
-- final `>` — tokens: lParen a greaterThan b rParen greaterThan.
example : taScan [3, 0, 2, 0, 4, 2] 1 = 7 := by decide

-- Angle brackets inside braces (lambda) are ignored.
example : taScan [7, 0, 2, 8, 2] 1 = 6 := by decide

-- Angle brackets inside brackets are ignored.
example : taScan [5, 2, 6, 2] 1 = 5 := by decide

-- Angle brackets inside template expressions are ignored.
example : taScan [9, 2, 10, 2] 1 = 5 := by decide

-- Nested group inside the angle: `<List<(x)>` — hmm irrelevant; simpler:
-- multiple closing with nesting balance.
example : taScan [1, 1, 2, 2, 2] 1 = 6 := by decide

-- Unbalanced extra close inside group does not end the scan:
-- `<(x)>` where `>` at the end — tokens: lParen x rParen greaterThan.
example : taScan [3, 0, 4, 2] 1 = 5 := by decide

-- EOF inside an expression group yields 0.
example : taScan [3, 0, 2] 1 = 0 := by decide

example (phase kind : UInt8) :
    (Runtime.ParserTypeRefArgumentStep.run ⟨phase, kind⟩).action =
      TypeArguments.FFI.typeRefArgumentStepFrom phase kind := rfl

end ParserProofs.Tests
