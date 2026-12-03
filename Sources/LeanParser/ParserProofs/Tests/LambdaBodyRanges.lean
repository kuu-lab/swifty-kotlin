import ParserProofs.LambdaBodyRanges

namespace ParserProofs.Tests

open ParserProofs

def other : Nat := 0
def semi : Nat := 1
def elseKw : Nat := 2
def ifKw : Nat := 3
def nl : Nat := 256       -- newline flag
def cont : Nat := 512     -- continuation oracle

-- Single statement, no splits: one range covering everything.
example : lbScan [other, other, other] = [(0, 3)] := by native_decide

-- Semicolon split: `a; b` → two ranges.
example : lbScan [other, semi, other] = [(0, 1), (2, 3)] := by native_decide

-- Newline split without continuation.
example : lbScan [other, other + nl, other] = [(0, 1), (1, 3)] := by native_decide

-- Newline with continuation oracle: no split.
example : lbScan [other, other + nl + cont, other] = [(0, 3)] := by native_decide

-- Empty statements collapse: `a;;b` → two ranges, empties skipped.
example : lbScan [other, semi, semi, other] = [(0, 1), (3, 4)] := by native_decide

-- Newline at the very first token does not emit an empty leading range.
example : lbScan [other + nl, other] = [(0, 2)] := by native_decide

-- Nested parens suppress both split kinds: `a(b;c)` — semicolon inside
-- parens must not split.
example : lbScan [other, 4, other, semi, other, 5] = [(0, 6)] := by native_decide

-- Braces suppress newline splits inside.
example : lbScan [other, 8, other, other + nl, other, 9] = [(0, 6)] := by native_decide

-- `if … ; else` keeps the else with the if: no split at the semicolon.
-- tokens: if a ; else b → single range.
example : lbScan [ifKw, other, semi, elseKw, other] = [(0, 5)] := by native_decide

-- Newline before `else` with unpaired if: no split.
example : lbScan [ifKw, other, elseKw + nl, other] = [(0, 4)] := by native_decide

-- Newline before `else` without an unpaired if DOES split.
example : lbScan [other, elseKw + nl, other] = [(0, 1), (1, 3)] := by native_decide

-- After the else is consumed the if count is paired: a later newline splits.
-- if a else b \n c → the newline token c splits after `b`.
example : lbScan [ifKw, other, elseKw, other, other + nl] = [(0, 4), (4, 5)] := by native_decide

-- Trailing newline token: the final flush covers the remaining group.
example : lbScan [other, other + nl] = [(0, 1), (1, 2)] := by native_decide

-- Semicolon resets the if count: `if a; b else` — after the split the else
-- no longer belongs to the if. Hmm — actually `;` followed by non-else
-- splits; the else later splits normally.
example : lbScan [ifKw, other, semi, other, elseKw + nl, other] =
    [(0, 2), (3, 4), (4, 6)] := by native_decide

end ParserProofs.Tests
