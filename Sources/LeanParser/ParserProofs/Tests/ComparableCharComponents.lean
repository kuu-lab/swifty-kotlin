import ParserProofs.ComparableCharComponents

namespace ParserProofs.Tests.ComparableCharComponents

open ParserProofs.ComparableCharComponents

example : selectIndices 4 [(0, 1), (1, 2)] [] = [0, 1, 2, 3] := by native_decide
example : selectIndices 4 [(0, 1), (1, 2), (2, 0)] [1] = [3] := by native_decide
example : selectIndices 3 [(0, 1)] [2] = [0, 1] := by native_decide
example : selectIndices 4 [(0, 1), (1, 2)] [2] = [3] := by native_decide
example : selectIndices 5 [(2, 1), (0, 1), (3, 4)] [4] =
    selectIndices 5 [(3, 4), (1, 2), (1, 0)] [4] := by native_decide

end ParserProofs.Tests.ComparableCharComponents
