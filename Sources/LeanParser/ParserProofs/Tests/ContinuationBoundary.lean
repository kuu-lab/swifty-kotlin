import ParserProofs.ContinuationBoundary

namespace ParserProofs.Tests

open ParserProofs

-- `@label` + loop keyword continues.
example : cbDecide [] 1 11 2 0 0 = true := by native_decide
example : cbDecide [] 1 11 3 0 0 = true := by native_decide
example : cbDecide [] 1 11 4 0 0 = true := by native_decide

-- `@label` + non-loop does not take that branch.
example : cbDecide [] 1 11 0 0 0 = false := by native_decide

-- Binary operator at line end continues (word = class + 256 flag).
example : cbDecide [] 268 0 0 0 0 = true := by native_decide

-- `>` at line end does not (it is not a continuation operator here).
example : cbDecide [] (256 + 13) 0 0 0 0 = false := by native_decide

-- Binary op after a label reference does not continue (label ref exclusion).
example : cbDecide [] 268 1 0 0 0 = true := by native_decide

-- Assign at line end is a binary operator and continues.
example : cbDecide [] (256 + 10) 0 0 0 0 = true := by native_decide

-- Open paren / comma at line end continue.
example : cbDecide [] 5 0 0 0 0 = true := by native_decide
example : cbDecide [] 6 0 0 0 0 = true := by native_decide

-- Unclosed delimiters force a merge even with nothing else pending.
example : cbDecide [5, 0] 0 0 0 0 0 = true := by native_decide
example : cbDecide [9, 0] 0 0 0 0 0 = true := by native_decide
example : cbDecide [17, 0] 0 0 0 0 0 = true := by native_decide
example : cbDecide [5, 7] 0 0 0 0 0 = false := by native_decide
example : cbDecide [9, 19] 0 0 0 0 0 = false := by native_decide

-- Oracle continuations.
example : cbDecide [] 0 0 0 0 1 = true := by native_decide
example : cbDecide [] 0 0 0 0 2 = true := by native_decide
example : cbDecide [] 0 0 0 0 4 = true := by native_decide

-- No next token: no continuation.
example : cbDecide [] 0 0 0 0 0 = false := by native_decide

-- Anonymous function continuation requires the flag, rParen, fun/modifier,
-- and the oracle bit: bits 3 and 8 → 0b100001000 = 264.
example : cbDecide [] 7 0 14 0 264 = true := by native_decide
example : cbDecide [] 7 0 14 0 8 = false := by native_decide
example : cbDecide [] 0 0 14 0 264 = false := by native_decide

-- The do-while prefix scanner accepts `do` after zero or more label pairs.
example : cbIsDoWhileExpressionPrefix [] = false := by native_decide
example : cbIsDoWhileExpressionPrefix [4] = true := by native_decide
example : cbIsDoWhileExpressionPrefix [4, 9, 19] = true := by native_decide
example : cbIsDoWhileExpressionPrefix [11, 1, 4] = true := by native_decide
example : cbIsDoWhileExpressionPrefix [11, 1, 11, 1, 4] = true := by native_decide
example : cbIsDoWhileExpressionPrefix [256 + 11, 1, 4] = true := by native_decide

-- Non-label and malformed prefixes are rejected, including a trailing label
-- without `do`.
example : cbIsDoWhileExpressionPrefix [0, 4] = false := by native_decide
example : cbIsDoWhileExpressionPrefix [11, 4] = false := by native_decide
example : cbIsDoWhileExpressionPrefix [11, 1] = false := by native_decide
example : cbIsDoWhileExpressionPrefix [11, 1, 11] = false := by native_decide

-- do-while continuation is derived from the token classes; retired oracle
-- bit 4 (16) has no effect.
example : cbDecide [4, 9, 19] 19 9 3 0 0 = true := by native_decide
example : cbDecide [11, 1, 4, 9, 19] 19 9 3 0 0 = true := by native_decide
example : cbDecide [11, 1, 11, 1, 4, 9, 19] 19 9 3 0 0 = true := by native_decide
example : cbDecide [0, 4] 4 0 3 0 0 = false := by native_decide
example : cbDecide [11, 4] 4 11 3 0 0 = false := by native_decide
example : cbDecide [] 0 0 3 0 16 = false := by native_decide

-- Label at next line start is a hard boundary even with continuation bits.
example : cbDecide [] 0 0 11 1 32 = false := by native_decide
example : cbDecide [9, 19] 19 0 (256 + 11) 1 32 = false := by native_decide

-- Next-line continuation tokens: bit5=32.
example : cbDecide [] 0 0 14 0 32 = true := by native_decide
example : cbDecide [] 0 0 6 0 0 = true := by native_decide
example : cbDecide [] 0 0 7 0 0 = true := by native_decide
example : cbDecide [] 0 0 8 0 0 = true := by native_decide

-- Declaration assignment: bit6=64.
example : cbDecide [] 0 0 10 0 64 = true := by native_decide
example : cbDecide [] 0 0 10 0 0 = false := by native_decide

-- Trailing lambda: bit7=128.
example : cbDecide [] 0 0 9 0 128 = true := by native_decide
example : cbDecide [] 0 0 9 0 0 = false := by native_decide


-- The fused runtime scan preserves delimiter depth and the last two token words.
example : (cbScanPrevious [268, 5]).last = 5 := by native_decide
example : (cbScanPrevious [268, 5]).penultimate = 268 := by native_decide
example : (cbScanPrevious [5, 7]).hasUnclosed = false := by native_decide
example : (cbScanPrevious [5, 0]).hasUnclosed = true := by native_decide
example : (cbScanPrevious [9, 19, 17]).hasUnclosed = true := by native_decide

end ParserProofs.Tests
