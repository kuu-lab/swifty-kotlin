import ParserProofs.StatementRanges

namespace ParserProofs.Tests

open ParserProofs

def other : Nat := 0
def semi : Nat := 1
def nl : Nat := 256
def cont : Nat := 512

-- Single group, no splits.
example : srScan [other, other] = [(0, 2)] := by native_decide

-- Semicolon split; semicolons are excluded from ranges.
example : srScan [other, semi, other] = [(0, 1), (2, 3)] := by native_decide

-- Consecutive semicolons produce no empty ranges.
example : srScan [other, semi, semi, other] = [(0, 1), (3, 4)] := by native_decide

-- Leading semicolons are skipped.
example : srScan [semi, semi, other] = [(2, 3)] := by native_decide

-- Newline split without continuation.
example : srScan [other, other + nl, other] = [(0, 1), (1, 3)] := by native_decide

-- Newline with continuation: no split.
example : srScan [other, other + nl + cont, other] = [(0, 3)] := by native_decide

-- Leading newline token: no empty first range.
example : srScan [other + nl, other] = [(0, 2)] := by native_decide

-- Nested parens suppress semicolons and newlines.
example : srScan [other, 4, other, semi, other + nl, 5] = [(0, 6)] := by native_decide

-- Braces suppress splits.
example : srScan [other, 8, other, semi, 9] = [(0, 5)] := by native_decide

-- Templates suppress splits.
example : srScan [other, 10, other, semi, 11] = [(0, 5)] := by native_decide

-- Depth closes: after the paren closes, splits resume.
example : srScan [4, semi, 5, other, semi, other] = [(0, 4), (5, 6)] := by native_decide

-- Order preservation across several splits.
example : srScan [other, semi, other, other + nl, other] = [(0, 1), (2, 3), (3, 5)] := by native_decide

end ParserProofs.Tests
