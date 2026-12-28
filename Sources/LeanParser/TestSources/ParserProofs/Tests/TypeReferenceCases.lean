import ParserProofs.TypeReferencePlans

section

/-! ## AnnotatedFunctionType -/

namespace ParserProofs.Tests.AnnotatedFunctionType

open ParserProofs.AnnotatedFunctionType

example : decide false .absent .other 0 = .unchanged := rfl
example : decide true .missing .functionType 0 = .missingContextCount := rfl
example : decide true .invalid (.functionN 1) 2 = .invalidContextCount := rfl
example : decide true (.count 4) .functionType 0 = .unchanged := rfl
example : decide true (.count 0) .other 0 = .requiresFunctionN true := rfl
example : decide true .absent .negativeArity 0 = .contextCountExceedsArity := rfl
example : decide true (.count 3) (.functionN 2) 1 = .contextCountExceedsArity := rfl
example : decide true (.count 2) (.functionN 2) 2 = .wrongArgumentCount true := rfl
example : decide true (.count 2) (.functionN 2) 3 = .missingReceiver := rfl
example : decide true .absent (.functionN 0) 1 = .extensionOnFunctionZero := rfl
example : decide true (.count 0) (.functionN 0) 1 = .missingReceiver := rfl
example : decide false (.count 2) (.functionN 2) 3 = .normalize ⟨2, none, 2, 2⟩ := rfl
example : decide true (.count 2) (.functionN 4) 5 = .normalize ⟨2, some 2, 3, 4⟩ := rfl
example : decide true .absent (.functionN 9223372036854775807) 1 = .wrongArgumentCount false := rfl
example : decide false (.count 9223372036854775807) (.functionN 1) 2 =
    .contextCountExceedsArity := rfl

end ParserProofs.Tests.AnnotatedFunctionType

end

section

/-! ## NamedTypeScan -/

namespace ParserProofs.Tests

open ParserProofs

-- name class=1, dot=2, lt=3, question=4

-- Simple name: success, consumed 1, one segment.
example : ntScan [(1, 0)] =
    { success := true, consumed := 1, nullable := false, segments := 1 } := by decide +kernel

-- Empty input: failure consumes nothing.
example : ntScan [] =
    { success := false, consumed := 0, nullable := false, segments := 0 } := by decide +kernel

-- Non-name first token: failure consumes nothing.
example : ntScan [(2, 0), (1, 0)] =
    { success := false, consumed := 0, nullable := false, segments := 0 } := by decide +kernel

-- Qualified path `a.b.c` consumes 5 tokens, 3 segments.
example : ntScan [(1, 0), (2, 0), (1, 0), (2, 0), (1, 0)] =
    { success := true, consumed := 5, nullable := false, segments := 3 } := by decide +kernel

-- Trailing dot without a following name is not consumed.
example : ntScan [(1, 0), (2, 0), (0, 0)] =
    { success := true, consumed := 1, nullable := false, segments := 1 } := by decide +kernel

-- Dot at end of input: the dot is not consumed.
example : ntScan [(1, 0), (2, 0)] =
    { success := true, consumed := 1, nullable := false, segments := 1 } := by decide +kernel

-- Nullable suffix consumed exactly once.
example : ntScan [(1, 0), (4, 0), (4, 0)] =
    { success := true, consumed := 2, nullable := true, segments := 1 } := by decide +kernel

-- Type arguments width oracle: `a<...>` with width 4 then `?`.
example : ntScan [(1, 0), (3, 4), (0, 0), (0, 0), (0, 0), (4, 0)] =
    { success := true, consumed := 6, nullable := true, segments := 1 } := by decide +kernel

-- Width-0 oracle means no type arguments: the `<` stops the scan.
example : ntScan [(1, 0), (3, 0), (4, 0)] =
    { success := true, consumed := 1, nullable := false, segments := 1 } := by decide +kernel

-- Qualified with args on later segment: `a.b<X>` width 2 at index 3.
example : ntScan [(1, 0), (2, 0), (1, 0), (3, 2), (0, 0)] =
    { success := true, consumed := 5, nullable := false, segments := 2 } := by decide +kernel

-- Stop position before a non-path token.
example : ntScan [(1, 0), (0, 0), (2, 0), (1, 0)] =
    { success := true, consumed := 1, nullable := false, segments := 1 } := by decide +kernel

end ParserProofs.Tests

end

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

end ParserProofs.Tests
