import ParserProofs.FrontendControlFlow

namespace ParserProofs

-- bit helpers: cls + while*8 + semi*16 + stop*32 + nl*64 + split*128
def x : Nat := 0
def wh : Nat := 8
def semi : Nat := 16
def stopW : Nat := 32
def nlSplit : Nat := 64 + 128
def lp : Nat := 1
def rp : Nat := 2
def lc : Nat := 5
def rc : Nat := 6

-- basic: [x, while] → body consumes 1, stops before while
#eval decide (dbsScanBody [x, wh] = 1)

-- EOF stop: [x, x] → consumes all 2
#eval decide (dbsScanBody [x, x] = 2)

-- empty input → 0
#eval decide (dbsScanBody [] = 0)

-- first while does NOT stop (body empty): [while, x] → 2
#eval decide (dbsScanBody [wh, x] = 2)

-- shouldStop on first token → 0 (zero-body fallback case)
#eval decide (dbsScanBody [stopW, x] = 0)

-- shouldStop later: [x, stop] → 1
#eval decide (dbsScanBody [x, stopW] = 1)

-- newline+split after body: [x, nlSplit] → 1
#eval decide (dbsScanBody [x, nlSplit] = 1)

-- newline+split as FIRST token doesn't stop: [nlSplit, x] → 2
#eval decide (dbsScanBody [nlSplit, x] = 2)

-- newline without split bit: no stop
#eval decide (dbsScanBody [x, 64] = 2)

-- semicolon at top level stops AFTER consuming: [x, semi, x] → 2
#eval decide (dbsScanBody [x, semi, x] = 2)

-- semicolon inside parens doesn't stop: [lp, semi, rp, x] → 4
#eval decide (dbsScanBody [lp, semi, rp, x] = 4)

-- while inside braces doesn't stop: [lc, wh, rc, wh] → 3
#eval decide (dbsScanBody [lc, wh, rc, wh] = 3)

-- unclosed brace hides while: [x, lc, wh] → 3 (EOF)
#eval decide (dbsScanBody [x, lc, wh] = 3)

-- after braces close, while visible again: [x, lc, rc, wh] → 3
#eval decide (dbsScanBody [x, lc, rc, wh] = 3)

-- semicolon inside brackets doesn't stop: [x, 3, semi, 4, semi, x] → 5
-- (3 = lbracket, 4 = rbracket)
#eval decide (dbsScanBody [x, 3, semi, 4, semi, x] = 5)

-- theorem instances of the bounded property
theorem dbs_bounded_instance : dbsScanBody [x, wh, x] ≤ 3 := by native_decide

-- zero-body progress: when the first token is plain, at least one token
-- is consumed before any stop — the fallback loop body never stalls
theorem dbs_progress_plain_first : dbsScanBody [x, stopW] ≥ 1 := by native_decide

-- stop position precision: scan stops exactly at the top-level while
theorem dbs_stops_at_while : dbsScanBody [x, x, wh, x] = 2 := by native_decide

end ParserProofs
