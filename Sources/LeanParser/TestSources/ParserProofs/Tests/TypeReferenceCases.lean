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
