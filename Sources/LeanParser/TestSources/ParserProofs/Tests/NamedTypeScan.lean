import ParserProofs.TypeReferenceSyntax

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
