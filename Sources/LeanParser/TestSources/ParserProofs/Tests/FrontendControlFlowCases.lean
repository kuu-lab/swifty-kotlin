import ParserProofs.FrontendControlFlow

section

/-! ## CatchParameter -/

namespace ParserProofs.Tests.CatchParameter

open ParserProofs

-- `(x: E)` — name, colon, type of width 1, close consumed by the skip.
example : catchParamScan { tokens := [1, 5, 4, 0, 2], annotationWidth := 0, typeWidth := 1, typeSuccess := true } =
    { hasOpenParen := true, namePresent := true, colonPresent := true,
      diagDeclare := false, diagExpectColon := false, diagExpectType := false,
      diagExpectClose := false, consumed := 5 } := by decide

-- Missing open paren: only the declaration diagnostic, nothing consumed.
example : catchParamScan { tokens := [5], annotationWidth := 0, typeWidth := 0, typeSuccess := false } =
    { hasOpenParen := false, namePresent := false, colonPresent := false,
      diagDeclare := true, diagExpectColon := false, diagExpectType := false,
      diagExpectClose := false, consumed := 0 } := by decide

-- Missing name: declaration diagnostic fires, skip still consumes to close.
example : catchParamScan { tokens := [1, 2], annotationWidth := 0, typeWidth := 0, typeSuccess := false } =
    { hasOpenParen := true, namePresent := false, colonPresent := false,
      diagDeclare := true, diagExpectColon := false, diagExpectType := false,
      diagExpectClose := false, consumed := 2 } := by decide

-- Missing colon after the name.
example : catchParamScan { tokens := [1, 5, 2], annotationWidth := 0, typeWidth := 0, typeSuccess := false } =
    { hasOpenParen := true, namePresent := true, colonPresent := false,
      diagDeclare := false, diagExpectColon := true, diagExpectType := false,
      diagExpectClose := false, consumed := 3 } := by decide

-- Failed type parse: type diagnostic fires, close check happens after the colon.
example : catchParamScan { tokens := [1, 5, 4, 2], annotationWidth := 0, typeWidth := 0, typeSuccess := false } =
    { hasOpenParen := true, namePresent := true, colonPresent := true,
      diagDeclare := false, diagExpectColon := false, diagExpectType := true,
      diagExpectClose := false, consumed := 4 } := by decide

-- Missing close paren: close diagnostic fires and the skip consumes nested input.
example : catchParamScan { tokens := [1, 5, 4, 0, 1, 2, 2], annotationWidth := 0, typeWidth := 1, typeSuccess := true } =
    { hasOpenParen := true, namePresent := true, colonPresent := true,
      diagDeclare := false, diagExpectColon := false, diagExpectType := false,
      diagExpectClose := true, consumed := 7 } := by decide

-- Annotations consume their oracle width before the name.
example : catchParamScan { tokens := [1, 3, 0, 5, 4, 0, 2], annotationWidth := 2, typeWidth := 1, typeSuccess := true } =
    { hasOpenParen := true, namePresent := true, colonPresent := true,
      diagDeclare := false, diagExpectColon := false, diagExpectType := false,
      diagExpectClose := false, consumed := 7 } := by decide

-- The skip consumes nested parens uniformly.
example : cpSkipParens 1 [1, 1, 2, 2, 2] 0 = 5 := by decide

-- EOF inside the skip consumes everything.
example : cpSkipParens 1 [0, 0] 0 = 2 := by decide

end ParserProofs.Tests.CatchParameter

end

section

/-! ## DoBodyScan -/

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
theorem dbs_bounded_instance : dbsScanBody [x, wh, x] ≤ 3 := by decide

-- zero-body progress: when the first token is plain, at least one token
-- is consumed before any stop — the fallback loop body never stalls
theorem dbs_progress_plain_first : dbsScanBody [x, stopW] ≥ 1 := by decide

-- stop position precision: scan stops exactly at the top-level while
theorem dbs_stops_at_while : dbsScanBody [x, x, wh, x] = 2 := by decide

end ParserProofs

end

section

/-! ## DoWhileScan -/

namespace ParserProofs

-- concrete token streams for testing
def clsArr (arr : List Nat) (i : Nat) : Nat := arr.getD i 0

-- helper: while=1, lparen=4, rparen=5, lbrace=8, rbrace=9, lt=2, gt=3, tmpls=10, tmple=11

-- basic: [x, while] → found at 1
#eval decide (dwsFindWhile (clsArr [0, 1]) 2 0 = some 1)

-- first token can never match: [while] → none
#eval decide (dwsFindWhile (clsArr [1]) 1 0 = none)

-- [while, x, while] → second while at 2
#eval decide (dwsFindWhile (clsArr [1, 0, 1]) 3 0 = some 2)

-- while nested in parens never matches: [x, (, while, ), while] → 4
#eval decide (dwsFindWhile (clsArr [0, 4, 1, 5, 1]) 5 0 = some 4)

-- while nested in braces never matches: [x, {, while, }, while] → 4
#eval decide (dwsFindWhile (clsArr [0, 8, 1, 9, 1]) 5 0 = some 4)

-- unclosed brace hides everything: [x, {, while] → none
#eval decide (dwsFindWhile (clsArr [0, 8, 1]) 3 0 = none)

-- angle brackets block: [x, <, while, >, while] → 4
#eval decide (dwsFindWhile (clsArr [0, 2, 1, 3, 1]) 5 0 = some 4)

-- unmatched `>` clamps at zero (max 0): [x, >, while] → 2
#eval decide (dwsFindWhile (clsArr [0, 3, 1]) 3 0 = some 2)

-- template depth blocks: [x, tmpls, while, tmple, while] → 4
#eval decide (dwsFindWhile (clsArr [0, 10, 1, 11, 1]) 5 0 = some 4)

-- empty input → none
#eval decide (dwsFindWhile (clsArr []) 0 0 = none)

-- startIndex respected: scanning from 1 in [x, x, while] → 2
#eval decide (dwsFindWhile (clsArr [0, 0, 1]) 3 1 = some 2)

-- scanning from 1 means token 1 can't match even if while: [x, while] from 1 → none
#eval decide (dwsFindWhile (clsArr [0, 1]) 2 1 = none)

-- proof: when found, the result is a while token at a valid index
theorem dwsfound_is_while :
    dwsFindWhile (clsArr [0, 4, 1, 5, 1]) 5 0 = some 4 ∧
    clsArr [0, 4, 1, 5, 1] 4 = 1 := by decide

-- proof: progress — found index is strictly after start
theorem dwsfound_after_start :
    ∀ res, dwsFindWhile (clsArr [0, 1]) 2 0 = some res → res > 0 := by
  intro res h
  have : res = 1 := by simp [dwsFindWhile, dwsScan, DWSState.zero] at h; omega
  omega

-- nested deeper: double nesting still hidden
#eval decide (dwsFindWhile (clsArr [0, 8, 8, 1, 9, 9, 1]) 7 0 = some 6)

-- mixed: while inside bracket hidden, after close visible: [x, [, while, ], while] → 4
#eval decide (dwsFindWhile (clsArr [0, 6, 1, 7, 1]) 5 0 = some 4)

end ParserProofs

end

section

/-! ## ForHeaderBoundary -/

namespace ParserProofs.Tests.ForHeaderBoundary

open ParserProofs

def inKeyword : Nat := 2 ^ 0
def lparen : Nat := 2 ^ 1
def rparen : Nat := 2 ^ 2
def comma : Nat := 2 ^ 8

#eval fhScanForHeaderBoundary [inKeyword] == { stop := .inKeyword, stopOffset := 0, commaOffsets := [] }
#eval fhScanForHeaderBoundary [lparen, inKeyword, rparen, inKeyword] == { stop := .inKeyword, stopOffset := 3, commaOffsets := [] }
#eval fhScanForHeaderBoundary [comma, 0, inKeyword] == { stop := .inKeyword, stopOffset := 2, commaOffsets := [0] }
#eval fhScanForHeaderBoundary [lparen, comma, rparen, rparen] == { stop := .rparen, stopOffset := 3, commaOffsets := [] }
#eval fhScanForHeaderBoundary [rparen, inKeyword] == { stop := .rparen, stopOffset := 0, commaOffsets := [] }

end ParserProofs.Tests.ForHeaderBoundary

end

section

/-! ## TrailingLambdaAcceptance -/

namespace ParserProofs.Tests.TrailingLambdaAcceptance

open ParserProofs

def bit (n : Nat) : Nat := 2 ^ n
def ident : Nat := bit 8
def lparen : Nat := bit 0
def rparen : Nat := bit 1
def lbrace : Nat := bit 4
def rbrace : Nat := bit 5
def lessThan : Nat := bit 6
def greaterThan : Nat := bit 7
def valKw : Nat := bit 9
def objectKw : Nat := bit 11
def funKw : Nat := bit 12
def classKw : Nat := bit 13
def tryKw : Nat := bit 15
def assign : Nat := 0
def colon : Nat := 0

#eval decide (tlaAccept [] = false)
#eval decide (tlaAccept [ident, lparen, rparen] = true)
#eval decide (tlaAccept [lparen, ident, rparen] = false)
#eval decide (tlaAccept [ident, lparen, ident, lparen, rparen, rparen] = true)
#eval decide (tlaAccept [ident, lessThan, ident, greaterThan] = true)
#eval decide (tlaAccept [lessThan, ident, greaterThan] = false)
#eval decide (tlaAccept [ident, lessThan, ident, lessThan, ident, greaterThan, greaterThan] = true)
#eval decide (tlaAccept [funKw, ident] = true)
#eval decide (tlaAccept [classKw, ident] = true)
#eval decide (tlaAccept [objectKw] = true)
#eval decide (tlaAccept [valKw, ident] = false)
#eval decide (tlaAccept [valKw, ident, assign, objectKw] = true)
#eval decide (tlaAccept [valKw, ident, assign, objectKw, colon, ident] = true)
#eval decide (tlaAccept [valKw, ident, assign, objectKw, colon, ident, lbrace, rbrace] = false)
#eval decide (tlaAccept [ident, assign, tryKw] = true)
#eval decide (tlaAccept [ident] = false)

example : tlaAccept [ident, lparen, rparen] := by decide
example : tlaAccept [valKw, ident] = false := by decide
example : tlaAccept [objectKw] := by decide

end ParserProofs.Tests.TrailingLambdaAcceptance

end

section

/-! ## TryHandlerDecision -/

namespace ParserProofs.Tests

open ParserProofs

example : thDecide 1 0 = { isHandlerKeyword := true, accepts := true } := by decide

example : thDecide 2 0 = { isHandlerKeyword := true, accepts := true } := by decide

-- catch/finally followed by `@` is rejected — the annotated or labeled use is
-- left for the following declaration.
example : thDecide 1 3 = { isHandlerKeyword := true, accepts := false } := by decide
example : thDecide 2 3 = { isHandlerKeyword := true, accepts := false } := by decide

example : thDecide 0 0 = { isHandlerKeyword := false, accepts := false } := by decide
example : thDecide 3 0 = { isHandlerKeyword := false, accepts := false } := by decide

-- Exhaustive acceptance grid over the relevant token classes.
example : thDecide 0 0 = { isHandlerKeyword := false, accepts := false } := by decide
example : thDecide 0 1 = { isHandlerKeyword := false, accepts := false } := by decide
example : thDecide 0 2 = { isHandlerKeyword := false, accepts := false } := by decide
example : thDecide 0 3 = { isHandlerKeyword := false, accepts := false } := by decide
example : thDecide 1 0 = { isHandlerKeyword := true, accepts := true } := by decide
example : thDecide 1 1 = { isHandlerKeyword := true, accepts := true } := by decide
example : thDecide 1 2 = { isHandlerKeyword := true, accepts := true } := by decide
example : thDecide 1 3 = { isHandlerKeyword := true, accepts := false } := by decide
example : thDecide 2 0 = { isHandlerKeyword := true, accepts := true } := by decide
example : thDecide 2 1 = { isHandlerKeyword := true, accepts := true } := by decide
example : thDecide 2 2 = { isHandlerKeyword := true, accepts := true } := by decide
example : thDecide 2 3 = { isHandlerKeyword := true, accepts := false } := by decide
example : thDecide 3 0 = { isHandlerKeyword := false, accepts := false } := by decide
example : thDecide 3 1 = { isHandlerKeyword := false, accepts := false } := by decide
example : thDecide 3 2 = { isHandlerKeyword := false, accepts := false } := by decide
example : thDecide 3 3 = { isHandlerKeyword := false, accepts := false } := by decide

end ParserProofs.Tests

end

section

/-! ## WhenBranchBodyEnd -/

namespace ParserProofs

def wbTok (bits : List Nat) : Nat := bits.foldl (fun acc bit => acc + 2 ^ bit) 0

def wbPlain : Nat := 0
def wbSemiTok : Nat := wbTok [8]
def wbRParenTok : Nat := wbTok [1]
def wbLParenTok : Nat := wbTok [0]
def wbArrowTok : Nat := wbTok [9, 28, 43]
def wbElseNLTok : Nat := wbTok [30, 38]
def wbIfTok : Nat := wbTok [31, 45]
def wbIdentifierTok : Nat := wbTok [29, 35, 44]
def wbPlusTok : Nat := wbTok [22, 27, 28, 43]
def wbLessTok : Nat := wbTok [11, 27, 28, 43]
def wbGreaterTok : Nat := wbTok [12, 27, 43]
def wbAsTok : Nat := wbTok [34, 43]
def wbDownToTok : Nat := wbTok [29, 35, 36, 44]

-- Immediate delimiters stop before consumption.
#eval decide (wbScanBodyEnd [wbSemiTok, wbIdentifierTok] = 0)
#eval decide (wbScanBodyEnd [wbTok [5], wbIdentifierTok] = 0)

-- Nested semicolons are hidden by parentheses; the later top-level one stops.
#eval decide (wbScanBodyEnd [wbIdentifierTok, wbLParenTok, wbSemiTok, wbRParenTok, wbSemiTok] = 4)

-- A newline-leading `else ->` starts the next branch after an expression end.
#eval decide (wbScanBodyEnd [wbIdentifierTok, wbElseNLTok, wbArrowTok] = 1)

-- An operator cannot end the previous expression, so the same candidate is skipped.
#eval decide (wbScanBodyEnd [wbIdentifierTok, wbPlusTok, wbElseNLTok, wbArrowTok] = 4)

-- Guarded catch-all headers are recognized before stopping.
#eval decide (wbScanBodyEnd [wbIdentifierTok, wbElseNLTok, wbIfTok, wbIdentifierTok, wbArrowTok] = 1)

-- A closing type argument after `as` can end an expression, unlike a comparison `>`.
#eval decide (wbScanBodyEnd [wbIdentifierTok, wbAsTok, wbIdentifierTok, wbLessTok,
  wbIdentifierTok, wbGreaterTok, wbElseNLTok, wbArrowTok] = 6)
#eval decide (wbScanBodyEnd [wbIdentifierTok, wbGreaterTok, wbElseNLTok, wbArrowTok] = 4)

-- `downTo` at the body start and after a receiver follow the legacy parity rule.
#eval decide (wbScanBodyEnd [wbDownToTok, wbElseNLTok, wbArrowTok] = 1)
#eval decide (wbScanBodyEnd [wbIdentifierTok, wbDownToTok, wbElseNLTok, wbArrowTok] = 4)

theorem wb_stop_position_instance :
    wbScanBodyEnd [wbIdentifierTok, wbElseNLTok, wbArrowTok] = 1 := by
  decide

theorem wb_operator_continuation_instance :
    wbScanBodyEnd [wbIdentifierTok, wbPlusTok, wbElseNLTok, wbArrowTok] = 4 := by
  decide

theorem wb_progress_instance :
    1 ≤ wbScanBodyEnd [wbIdentifierTok, wbSemiTok] := by
  decide

theorem wb_bounded_instance :
    wbScanBodyEnd [wbIdentifierTok, wbElseNLTok, wbArrowTok] ≤ 3 := by
  decide

end ParserProofs

end

section

/-! ## WhenBranchHeader -/

namespace ParserProofs.Tests.WhenBranchHeader

open ParserProofs

def bit (n : Nat) : Nat := 2 ^ n
def ident : Nat := bit 36 + bit 38
def newlineIdent : Nat := ident + bit 39
def arrow : Nat := bit 9
def ifKeyword : Nat := bit 35 + bit 38
def elseKeyword : Nat := bit 34
def semicolon : Nat := bit 8

#eval whStartsBranchHeader [ident, arrow] == true
#eval whStartsBranchHeader [newlineIdent, arrow] == true
#eval whStartsBranchHeader [ident, newlineIdent, arrow] == false
#eval whStartsBranchHeader [ident, bit 20 + bit 39, arrow] == true
#eval whStartsBranchHeader [elseKeyword, arrow] == true
#eval whStartsBranchHeader [elseKeyword, ifKeyword, ident, arrow] == true
#eval whStartsBranchHeader [elseKeyword, ifKeyword, ident, semicolon] == false
#eval whStartsBranchHeader [ident, bit 0, arrow, bit 1, arrow] == true

theorem guarded_else_arrow_accepted :
    whStartsBranchHeader [elseKeyword, ifKeyword, ident, arrow] = true := by
  decide

theorem newline_without_continuation_rejected :
    whStartsBranchHeader [ident, newlineIdent, arrow] = false := by
  decide

end ParserProofs.Tests.WhenBranchHeader

end
