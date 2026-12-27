import ParserProofs.StatementAndDeclarationShapePlans

section

/-! ## StatementKind -/

namespace ParserProofs

-- explicit control kinds preserved regardless of children
#guard decide (skEncode (skClassify 1 []) = 1)
#guard decide (skEncode (skClassify 2 [1, 2]) = 2)
#guard decide (skEncode (skClassify 3 [0]) = 3)

-- call candidate with paren child → callExpr
#guard decide (skEncode (skClassify 4 [0, 2]) = 4)

-- call candidate with block child → callExpr
#guard decide (skEncode (skClassify 4 [1]) = 4)

-- call candidate with neither → statement
#guard decide (skEncode (skClassify 4 [0, 0]) = 0)
#guard decide (skEncode (skClassify 4 []) = 0)

-- other leading kinds → statement
#guard decide (skEncode (skClassify 0 [1, 2]) = 0)
#guard decide (skEncode (skClassify 5 [1]) = 0)

-- both bits set still callExpr
#guard decide (skEncode (skClassify 4 [3]) = 4)

end ParserProofs

end

section

/-! ## StatementRanges -/

namespace ParserProofs.Tests

open ParserProofs

def other : Nat := 0
def semi : Nat := 1
def nl : Nat := 256
def cont : Nat := 512

-- Single group, no splits.
example : srScan [other, other] = [(0, 2)] := by decide

-- Semicolon split; semicolons are excluded from ranges.
example : srScan [other, semi, other] = [(0, 1), (2, 3)] := by decide

-- Consecutive semicolons produce no empty ranges.
example : srScan [other, semi, semi, other] = [(0, 1), (3, 4)] := by decide

-- Leading semicolons are skipped.
example : srScan [semi, semi, other] = [(2, 3)] := by decide

-- Newline split without continuation.
example : srScan [other, other + nl, other] = [(0, 1), (1, 3)] := by decide

-- Newline with continuation: no split.
example : srScan [other, other + nl + cont, other] = [(0, 3)] := by decide

-- Leading newline token: no empty first range.
example : srScan [other + nl, other] = [(0, 2)] := by decide

-- Nested parens suppress semicolons and newlines.
example : srScan [other, 4, other, semi, other + nl, 5] = [(0, 6)] := by decide

-- Braces suppress splits.
example : srScan [other, 8, other, semi, 9] = [(0, 5)] := by decide

-- Templates suppress splits.
example : srScan [other, 10, other, semi, 11] = [(0, 5)] := by decide

-- Depth closes: after the paren closes, splits resume.
example : srScan [4, semi, 5, other, semi, other] = [(0, 4), (5, 6)] := by decide

-- Order preservation across several splits.
example : srScan [other, semi, other, other + nl, other] = [(0, 1), (2, 3), (3, 5)] := by decide

end ParserProofs.Tests

end
