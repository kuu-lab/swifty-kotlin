import ParserProofs.FrontendControlFlow
import ParserProofs.Runtime.FrontendControlFlowRuntime
import ParserProofs.Runtime.FrontendOperatorsRuntime
import ParserProofs.Runtime.ParameterPrefixes
import ParserProofs.WhenExpressionPlans


-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section

/- Original test module: FrontendControlFlowBoundaryCases. -/

section
namespace ParserProofs.Tests

open ParserProofs

-- `@label` + loop keyword continues.
example : cbDecide [] 1 11 2 0 0 = true := by decide
example : cbDecide [] 1 11 3 0 0 = true := by decide
example : cbDecide [] 1 11 4 0 0 = true := by decide

-- `@label` + non-loop does not take that branch.
example : cbDecide [] 1 11 0 0 0 = false := by decide

-- Binary operator at line end continues (word = class + 256 flag).
example : cbDecide [] 268 0 0 0 0 = true := by decide

-- `>` at line end does not (it is not a continuation operator here).
example : cbDecide [] (256 + 13) 0 0 0 0 = false := by decide

-- Binary op after a label reference does not continue (label ref exclusion).
example : cbDecide [] 268 1 0 0 0 = true := by decide

-- Assign at line end is a binary operator and continues.
example : cbDecide [] (256 + 10) 0 0 0 0 = true := by decide

-- Open paren / comma at line end continue.
example : cbDecide [] 5 0 0 0 0 = true := by decide
example : cbDecide [] 6 0 0 0 0 = true := by decide

-- Unclosed delimiters force a merge even with nothing else pending.
example : cbDecide [5, 0] 0 0 0 0 0 = true := by decide
example : cbDecide [9, 0] 0 0 0 0 0 = true := by decide
example : cbDecide [17, 0] 0 0 0 0 0 = true := by decide
example : cbDecide [5, 7] 0 0 0 0 0 = false := by decide
example : cbDecide [9, 19] 0 0 0 0 0 = false := by decide

-- Oracle continuations.
example : cbDecide [] 0 0 0 0 1 = true := by decide
example : cbDecide [] 0 0 0 0 2 = true := by decide
example : cbDecide [] 0 0 0 0 4 = true := by decide

-- No next token: no continuation.
example : cbDecide [] 0 0 0 0 0 = false := by decide

-- Anonymous function continuation requires the flag, rParen, fun/modifier,
-- and the oracle bit: bits 3 and 8 → 0b100001000 = 264.
example : cbDecide [] 7 0 14 0 264 = true := by decide
example : cbDecide [] 7 0 14 0 8 = false := by decide
example : cbDecide [] 0 0 14 0 264 = false := by decide

-- The do-while prefix scanner accepts `do` after zero or more label pairs.
example : cbIsDoWhileExpressionPrefix [] = false := by decide
example : cbIsDoWhileExpressionPrefix [4] = true := by decide
example : cbIsDoWhileExpressionPrefix [4, 9, 19] = true := by decide
example : cbIsDoWhileExpressionPrefix [11, 1, 4] = true := by decide
example : cbIsDoWhileExpressionPrefix [11, 1, 11, 1, 4] = true := by decide
example : cbIsDoWhileExpressionPrefix [256 + 11, 1, 4] = true := by decide

-- Non-label and malformed prefixes are rejected, including a trailing label
-- without `do`.
example : cbIsDoWhileExpressionPrefix [0, 4] = false := by decide
example : cbIsDoWhileExpressionPrefix [11, 4] = false := by decide
example : cbIsDoWhileExpressionPrefix [11, 1] = false := by decide
example : cbIsDoWhileExpressionPrefix [11, 1, 11] = false := by decide

-- do-while continuation is derived from the token classes; retired oracle
-- bit 4 (16) has no effect.
example : cbDecide [4, 9, 19] 19 9 3 0 0 = true := by decide
example : cbDecide [11, 1, 4, 9, 19] 19 9 3 0 0 = true := by decide
example : cbDecide [11, 1, 11, 1, 4, 9, 19] 19 9 3 0 0 = true := by decide
example : cbDecide [0, 4] 4 0 3 0 0 = false := by decide
example : cbDecide [11, 4] 4 11 3 0 0 = false := by decide
example : cbDecide [] 0 0 3 0 16 = false := by decide
example : cbDecide [4] 4 0 3 0 0 = true := by decide
example : cbDecide [4] 4 0 3 0 16 = false := by decide

-- Label at next line start is a hard boundary even with continuation bits.
example : cbDecide [] 0 0 11 1 32 = false := by decide
example : cbDecide [9, 19] 19 0 (256 + 11) 1 32 = false := by decide

-- Next-line continuation tokens: bit5=32.
example : cbDecide [] 0 0 14 0 32 = true := by decide
example : cbDecide [] 0 0 6 0 0 = true := by decide
example : cbDecide [] 0 0 7 0 0 = true := by decide
example : cbDecide [] 0 0 8 0 0 = true := by decide

-- Declaration assignment: bit6=64.
example : cbDecide [] 0 0 10 0 64 = true := by decide
example : cbDecide [] 0 0 10 0 0 = false := by decide

-- Trailing lambda: bit7=128.
example : cbDecide [] 0 0 9 0 128 = true := by decide
example : cbDecide [] 0 0 9 0 0 = false := by decide


-- The fused runtime scan preserves delimiter depth and the last two token words.
example : (cbScanPrevious [268, 5]).last = 5 := by decide
example : (cbScanPrevious [268, 5]).penultimate = 268 := by decide
example : (cbScanPrevious [5, 7]).hasUnclosed = false := by decide
example : (cbScanPrevious [5, 0]).hasUnclosed = true := by decide
example : (cbScanPrevious [9, 19, 17]).hasUnclosed = true := by decide

end ParserProofs.Tests

end

section
namespace ParserProofs

-- Pre-consumption branch selection and stop positions.
#guard decide (ptsPreAction {
  allowPropertyDelegation := true
  atTopLevel := true
  angleZero := true
  explicitBackingFieldStart := true
} = .break)

#guard decide (ptsPreAction {
  stopsAtFunctionDelegation := true
  atTopLevel := true
  tokAt := true
  expectsTypeName := true
  annotationComplete := true
} = .consumeFunctionAnnotation)

#guard decide (ptsPreAction {
  stopsAtFunctionDelegation := true
  atTopLevel := true
  tokCompanion := true
  nextObject := true
} = .returnImmediately)

#guard decide (ptsPreAction {
  stopsAtFunctionDelegation := true
  atTopLevel := true
  tokBy := true
} = .stopUnexpectedBy)

#guard decide (ptsPreAction {
  atTopLevel := true
  tokAt := true
  annotationComplete := true
} = .consumeGenericAnnotation)

#guard decide (ptsPreAction {
  atTopLevel := true
  tokLBrace := true
  allowClassDelegation := true
  sawSupertypeColon := true
  delegateBraceContinues := true
} = .consumeDelegateBrace)

#guard decide (ptsPreAction {
  atTopLevel := true
  tokLBrace := true
  inBlock := true
} = .parseInnerBlock)

#guard decide (ptsPreAction {
  atTopLevel := true
  tokLBrace := true
} = .parseOuterBlock)

#guard decide (ptsPreAction {} = .consumeToken)

-- Post-consumption newline priority.
#guard decide (ptsPostAction {
  tokSemicolon := true
  atTopLevel := true
} = .break)

#guard decide (ptsPostAction {
  nextLeadingNewline := true
  postConsumeStillGrouped := true
} = .continue)

#guard decide (ptsPostAction {
  nextLeadingNewline := true
  continuesAfterConsumed := true
} = .continue)

#guard decide (ptsPostAction {
  nextLeadingNewline := true
  continuesAfterConsumed := true
  startsGenuineDeclaration := true
} = .break)

#guard decide (ptsPostAction {
  nextLeadingNewline := true
  continuesBeforeNext := true
} = .continue)

#guard decide (ptsPostAction {
  nextLeadingNewline := true
  allowDeclarationAssignment := true
  nextAssign := true
} = .continue)

#guard decide (ptsPostAction {
  nextLeadingNewline := true
  allowDeclaredTypeColon := true
  nextColon := true
} = .continue)

#guard decide (ptsPostAction {
  nextLeadingNewline := true
  allowDeclaredTypeColon := true
  sawByKeyword := true
  nextColon := true
} = .break)

#guard decide (ptsPostAction {
  nextLeadingNewline := true
  allowDeclaredTypeColon := true
  sawByKeyword := true
  lastConsumedObject := true
  nextColon := true
} = .continue)

#guard decide (ptsPostAction {
  nextLeadingNewline := true
  consumedContextClause := true
  anonymousFunctionStart := true
} = .continue)

-- Final progress fallback.
#guard decide (ptsFinalAction {} = .forceConsume)
#guard decide (ptsFinalAction { progress := true } = .none)
#guard decide (ptsFinalAction { shouldStop := true } = .none)

-- Concrete theorem instances for stop position and progress.
theorem pts_tail_declaration_stop_instance :
    ptsPreAction {
      atTopLevel := true
      shouldStop := true
      genuineDeclarationBoundary := true
    } = .break := by
  decide

theorem pts_tail_newline_stop_instance :
    ptsPostAction { nextLeadingNewline := true } = .break := by
  decide

theorem pts_tail_progress_instance :
    ptsActionMakesProgress (ptsFinalAction {}) := by
  decide

end ParserProofs

end

section

/-! ## ControlFlowConditionTail -/

namespace TypeArguments.FFI

private def tailInput (tokens : List Kind) : Input :=
  ⟨tokens.length, fun index => { kind := (tokens.reverse[index]?).getD .eof }⟩

example : endsWithControlFlowCondition
    (tailInput [.whileKeyword, .openParen, .identifier, .closeParen]) false = true := rfl

example : endsWithControlFlowCondition
    (tailInput [.doKeyword, .openBrace, .closeBrace, .whileKeyword, .openParen, .identifier, .closeParen])
    false = false := rfl

example : endsWithControlFlowCondition
    (tailInput [.identifier, .at, .doKeyword, .nonToken, .whileKeyword, .openParen, .identifier, .closeParen])
    true = false := rfl

end TypeArguments.FFI

end

section

/-! ## ControlFlowStatementEnd -/

namespace ParserProofs.Tests

open TypeArguments.FFI
open Runtime.ControlFlowStatementEnd

private def endIndex (tokens : Array Kind) : Nat :=
  scan (fun index => tokens[index]?.getD .other) 0 {} 0 tokens.size

example : endIndex #[] = 0 := by decide

example : endIndex #[.elseKeyword, .other] = 0 := by decide

example : endIndex #[.other, .openAngle, .elseKeyword] = 2 := by decide

example : endIndex #[.ifKeyword, .ifKeyword, .elseKeyword, .elseKeyword, .elseKeyword] = 4 := by
  decide

example : endIndex #[.openParen, .elseKeyword, .closeParen, .elseKeyword] = 3 := by
  decide

example : endIndex #[.openBracket, .elseKeyword, .closeBracket, .elseKeyword] = 3 := by
  decide

example : endIndex #[.openBrace, .ifKeyword, .closeBrace, .elseKeyword] = 3 := by decide

example :
    endIndex #[.templateStart, .templateStart, .elseKeyword, .templateEnd,
      .ifKeyword, .templateEnd, .elseKeyword] = 6 := by decide

example : endIndex #[.ifKeyword, .templateStart, .elseKeyword, .templateEnd,
    .elseKeyword, .other] = 6 := by decide

example : endIndex #[.closeParen, .closeBracket, .closeBrace, .templateEnd, .elseKeyword] = 4 := by
  decide

end ParserProofs.Tests

end

end

section

/- Original test module: FrontendControlFlowCases. -/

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

-- A single comma after a parsed type is a valid close boundary.
example : catchParamScan { tokens := [1, 5, 4, 0, 6, 2, 0], annotationWidth := 0, typeWidth := 1, typeSuccess := true } =
    { hasOpenParen := true, namePresent := true, colonPresent := true,
      diagDeclare := false, diagExpectColon := false, diagExpectType := false,
      diagExpectClose := false, consumed := 6 } := by decide
example : catchParamScan { tokens := [1, 3, 0, 5, 4, 0, 6, 2], annotationWidth := 2, typeWidth := 1, typeSuccess := true } =
    { hasOpenParen := true, namePresent := true, colonPresent := true,
      diagDeclare := false, diagExpectColon := false, diagExpectType := false,
      diagExpectClose := false, consumed := 8 } := by decide

-- Double commas, a second parameter, missing close, or missing/failed type
-- retain existing diagnostics and recovery width.
example : catchParamScan { tokens := [1, 5, 4, 0, 6, 6, 2], annotationWidth := 0, typeWidth := 1, typeSuccess := true } =
    { hasOpenParen := true, namePresent := true, colonPresent := true,
      diagDeclare := false, diagExpectColon := false, diagExpectType := false,
      diagExpectClose := true, consumed := 7 } := by decide
example : catchParamScan { tokens := [1, 5, 4, 0, 6, 5, 4, 0, 2], annotationWidth := 0, typeWidth := 1, typeSuccess := true } =
    { hasOpenParen := true, namePresent := true, colonPresent := true,
      diagDeclare := false, diagExpectColon := false, diagExpectType := false,
      diagExpectClose := true, consumed := 9 } := by decide
example : catchParamScan { tokens := [1, 5, 4, 0, 6], annotationWidth := 0, typeWidth := 1, typeSuccess := true } =
    { hasOpenParen := true, namePresent := true, colonPresent := true,
      diagDeclare := false, diagExpectColon := false, diagExpectType := false,
      diagExpectClose := true, consumed := 5 } := by decide
example : catchParamScan { tokens := [1, 5, 4, 6, 2], annotationWidth := 0, typeWidth := 0, typeSuccess := false } =
    { hasOpenParen := true, namePresent := true, colonPresent := true,
      diagDeclare := false, diagExpectColon := false, diagExpectType := true,
      diagExpectClose := true, consumed := 5 } := by decide
example : catchParamScan { tokens := [1, 5, 6, 2], annotationWidth := 0, typeWidth := 0, typeSuccess := false } =
    { hasOpenParen := true, namePresent := true, colonPresent := false,
      diagDeclare := false, diagExpectColon := true, diagExpectType := false,
      diagExpectClose := true, consumed := 4 } := by decide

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
#guard decide (dbsScanBody [x, wh] = 1)

-- EOF stop: [x, x] → consumes all 2
#guard decide (dbsScanBody [x, x] = 2)

-- empty input → 0
#guard decide (dbsScanBody [] = 0)

-- first while does NOT stop (body empty): [while, x] → 2
#guard decide (dbsScanBody [wh, x] = 2)

-- shouldStop on first token → 0 (zero-body fallback case)
#guard decide (dbsScanBody [stopW, x] = 0)

-- shouldStop later: [x, stop] → 1
#guard decide (dbsScanBody [x, stopW] = 1)

-- newline+split after body: [x, nlSplit] → 1
#guard decide (dbsScanBody [x, nlSplit] = 1)

-- newline+split as FIRST token doesn't stop: [nlSplit, x] → 2
#guard decide (dbsScanBody [nlSplit, x] = 2)

-- newline without split bit: no stop
#guard decide (dbsScanBody [x, 64] = 2)

-- semicolon at top level stops AFTER consuming: [x, semi, x] → 2
#guard decide (dbsScanBody [x, semi, x] = 2)

-- semicolon inside parens doesn't stop: [lp, semi, rp, x] → 4
#guard decide (dbsScanBody [lp, semi, rp, x] = 4)

-- while inside braces doesn't stop: [lc, wh, rc, wh] → 3
#guard decide (dbsScanBody [lc, wh, rc, wh] = 3)

-- unclosed brace hides while: [x, lc, wh] → 3 (EOF)
#guard decide (dbsScanBody [x, lc, wh] = 3)

-- after braces close, while visible again: [x, lc, rc, wh] → 3
#guard decide (dbsScanBody [x, lc, rc, wh] = 3)

-- semicolon inside brackets doesn't stop: [x, 3, semi, 4, semi, x] → 5
-- (3 = lbracket, 4 = rbracket)
#guard decide (dbsScanBody [x, 3, semi, 4, semi, x] = 5)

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
#guard decide (dwsFindWhile (clsArr [0, 1]) 2 0 = some 1)

-- first token can never match: [while] → none
#guard decide (dwsFindWhile (clsArr [1]) 1 0 = none)

-- [while, x, while] → second while at 2
#guard decide (dwsFindWhile (clsArr [1, 0, 1]) 3 0 = some 2)

-- while nested in braces never matches: [x, {, while, }, while] → 4
#guard decide (dwsFindWhile (clsArr [0, 8, 1, 9, 1]) 5 0 = some 4)

-- unclosed brace hides everything: [x, {, while] → none
#guard decide (dwsFindWhile (clsArr [0, 8, 1]) 3 0 = none)

-- angle brackets block: [x, <, while, >, while] → 4
#guard decide (dwsFindWhile (clsArr [0, 2, 1, 3, 1]) 5 0 = some 4)

-- unmatched `>` clamps at zero (max 0): [x, >, while] → 2
#guard decide (dwsFindWhile (clsArr [0, 3, 1]) 3 0 = some 2)

-- template depth blocks: [x, tmpls, while, tmple, while] → 4
#guard decide (dwsFindWhile (clsArr [0, 10, 1, 11, 1]) 5 0 = some 4)

-- empty input → none
#guard decide (dwsFindWhile (clsArr []) 0 0 = none)

-- startIndex respected: scanning from 1 in [x, x, while] → 2
#guard decide (dwsFindWhile (clsArr [0, 0, 1]) 3 1 = some 2)

-- scanning from 1 means token 1 can't match even if while: [x, while] from 1 → none
#guard decide (dwsFindWhile (clsArr [0, 1]) 2 1 = none)

-- proof: when found, the result is a while token at a valid index
-- while nested in parens never matches: [x, (, while, ), while] → 4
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
#guard decide (dwsFindWhile (clsArr [0, 8, 8, 1, 9, 9, 1]) 7 0 = some 6)

-- mixed: while inside bracket hidden, after close visible: [x, [, while, ], while] → 4
#guard decide (dwsFindWhile (clsArr [0, 6, 1, 7, 1]) 5 0 = some 4)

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

#guard fhScanForHeaderBoundary [inKeyword] == { stop := .inKeyword, stopOffset := 0, commaOffsets := [] }
#guard fhScanForHeaderBoundary [lparen, inKeyword, rparen, inKeyword] == { stop := .inKeyword, stopOffset := 3, commaOffsets := [] }
#guard fhScanForHeaderBoundary [comma, 0, inKeyword] == { stop := .inKeyword, stopOffset := 2, commaOffsets := [0] }
#guard fhScanForHeaderBoundary [lparen, comma, rparen, rparen] == { stop := .rparen, stopOffset := 3, commaOffsets := [] }
#guard fhScanForHeaderBoundary [rparen, inKeyword] == { stop := .rparen, stopOffset := 0, commaOffsets := [] }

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

#guard decide (tlaAccept [] = false)
#guard decide (tlaAccept [lparen, ident, rparen] = false)
#guard decide (tlaAccept [ident, lparen, ident, lparen, rparen, rparen] = true)
#guard decide (tlaAccept [ident, lessThan, ident, greaterThan] = true)
#guard decide (tlaAccept [lessThan, ident, greaterThan] = false)
#guard decide (tlaAccept [ident, lessThan, ident, lessThan, ident, greaterThan, greaterThan] = true)
#guard decide (tlaAccept [funKw, ident] = true)
#guard decide (tlaAccept [classKw, ident] = true)
#guard decide (tlaAccept [valKw, ident, assign, objectKw] = true)
#guard decide (tlaAccept [valKw, ident, assign, objectKw, colon, ident] = true)
#guard decide (tlaAccept [valKw, ident, assign, objectKw, colon, ident, lbrace, rbrace] = false)
#guard decide (tlaAccept [ident, assign, tryKw] = true)
#guard decide (tlaAccept [ident] = false)

example : tlaAccept [ident, lparen, rparen] := by decide
example : tlaAccept [valKw, ident] = false := by decide
example : tlaAccept [objectKw] := by decide

end ParserProofs.Tests.TrailingLambdaAcceptance

end

section

/-! ## TryHandlerDecision -/

namespace ParserProofs.Tests

open ParserProofs

-- Exhaustive acceptance grid over the relevant token classes.
example : thDecide 0 0 = { isHandlerKeyword := false, accepts := false } := by decide
example : thDecide 0 1 = { isHandlerKeyword := false, accepts := false } := by decide
example : thDecide 0 2 = { isHandlerKeyword := false, accepts := false } := by decide
example : thDecide 0 3 = { isHandlerKeyword := false, accepts := false } := by decide
example : thDecide 1 0 = { isHandlerKeyword := true, accepts := true } := by decide
example : thDecide 1 1 = { isHandlerKeyword := true, accepts := true } := by decide
example : thDecide 1 2 = { isHandlerKeyword := true, accepts := true } := by decide
-- catch/finally followed by `@` is rejected — the annotated or labeled use is
-- left for the following declaration.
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
#guard decide (wbScanBodyEnd [wbSemiTok, wbIdentifierTok] = 0)
#guard decide (wbScanBodyEnd [wbTok [5], wbIdentifierTok] = 0)

-- Nested semicolons are hidden by parentheses; the later top-level one stops.
#guard decide (wbScanBodyEnd [wbIdentifierTok, wbLParenTok, wbSemiTok, wbRParenTok, wbSemiTok] = 4)

-- Guarded catch-all headers are recognized before stopping.
#guard decide (wbScanBodyEnd [wbIdentifierTok, wbElseNLTok, wbIfTok, wbIdentifierTok, wbArrowTok] = 1)

-- A closing type argument after `as` can end an expression, unlike a comparison `>`.
#guard decide (wbScanBodyEnd [wbIdentifierTok, wbAsTok, wbIdentifierTok, wbLessTok,
  wbIdentifierTok, wbGreaterTok, wbElseNLTok, wbArrowTok] = 6)
#guard decide (wbScanBodyEnd [wbIdentifierTok, wbGreaterTok, wbElseNLTok, wbArrowTok] = 4)

-- `downTo` at the body start and after a receiver follow the legacy parity rule.
#guard decide (wbScanBodyEnd [wbDownToTok, wbElseNLTok, wbArrowTok] = 1)
#guard decide (wbScanBodyEnd [wbIdentifierTok, wbDownToTok, wbElseNLTok, wbArrowTok] = 4)

-- A newline-leading `else ->` starts the next branch after an expression end.
theorem wb_stop_position_instance :
    wbScanBodyEnd [wbIdentifierTok, wbElseNLTok, wbArrowTok] = 1 := by
  decide

-- An operator cannot end the previous expression, so the same candidate is skipped.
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

#guard whStartsBranchHeader [ident, arrow] == true
#guard whStartsBranchHeader [newlineIdent, arrow] == true
#guard whStartsBranchHeader [ident, bit 20 + bit 39, arrow] == true
#guard whStartsBranchHeader [elseKeyword, arrow] == true
#guard whStartsBranchHeader [elseKeyword, ifKeyword, ident, semicolon] == false
#guard whStartsBranchHeader [ident, bit 0, arrow, bit 1, arrow] == true

theorem guarded_else_arrow_accepted :
    whStartsBranchHeader [elseKeyword, ifKeyword, ident, arrow] = true := by
  decide

theorem newline_without_continuation_rejected :
    whStartsBranchHeader [ident, newlineIdent, arrow] = false := by
  decide

end ParserProofs.Tests.WhenBranchHeader

end

end

section
section

/-! ## WhenBranchMerge -/

namespace ParserProofs.Tests.WhenBranchMerge

example : ParserProofs.initializationBranchMask true [true, false, true] = [true, false, true] := by
  decide

example : ParserProofs.initializationBranchMask false [true, false] = [false, false] := by
  decide

example : ParserProofs.includesIncomingState true = false := by
  decide

example : ParserProofs.resultIsUnit false true = true := by
  decide

example : ParserProofs.resultIsUnit true true = false := by
  decide

example : ParserProofs.localInitializedAtJoin true [true, false, true] [true, false, true] = true := by
  decide

example : ParserProofs.localInitializedAtJoin true [true, false, true] [true, false, false] = false := by
  decide

end ParserProofs.Tests.WhenBranchMerge

end

section

/-! ## WhenSubjectContextFunctionType -/

namespace TypeArguments.FFI

private def subjectWithContext (afterContext : List LexToken) : Input :=
  let tokens : List LexToken :=
    [{ kind := .declaration, valKeyword := true },
      { kind := .identifier, identifierLike := true }, { kind := .colon },
      { kind := .context, newline := true }, { kind := .openParen },
      { kind := .identifier }, { kind := .closeParen }] ++ afterContext
  { count := tokens.length, read := fun index => tokens[index]?.getD {} }

example :
    (match whenSubjectPrefixLookahead (subjectWithContext
      [{ kind := .openParen }, { kind := .closeParen }, { kind := .arrow },
        { kind := .identifier }, { kind := .assign }, { kind := .identifier },
        { kind := .closeParen }]) 0 12 with
    | (.found 11, []) => true
    | _ => false) = true := by decide

example :
    (match whenSubjectPrefixLookahead (subjectWithContext
      [{ kind := .funKeyword }, { kind := .identifier }, { kind := .openParen },
        { kind := .closeParen }, { kind := .assign }]) 0 12 with
    | (.declarationBoundary, []) => true
    | _ => false) = true := by decide

example :
    (match whenSubjectPrefixLookahead (subjectWithContext
      [{ kind := .modifier }, { kind := .openParen }, { kind := .closeParen },
        { kind := .arrow }, { kind := .identifier }, { kind := .assign }]) 0 14 with
    | (.found 12, []) => true
    | _ => false) = true := by decide

example :
    (match whenSubjectPrefixLookahead (subjectWithContext
      [{ kind := .identifier, identifierLike := true }, { kind := .openAngle },
        { kind := .identifier }, { kind := .closeAngle }, { kind := .dot },
        { kind := .openParen }, { kind := .closeParen }, { kind := .arrow },
        { kind := .identifier }, { kind := .assign }]) 0 18 with
    | (.found 16, []) => true
    | _ => false) = true := by decide

example :
    (match whenSubjectPrefixLookahead (subjectWithContext
      [{ kind := .identifier, identifierLike := true }, { kind := .questionDot },
        { kind := .openParen }, { kind := .closeParen }, { kind := .arrow },
        { kind := .identifier }, { kind := .assign }]) 0 16 with
    | (.found 13, []) => true
    | _ => false) = true := by decide

example :
    (match whenSubjectPrefixLookahead (subjectWithContext
      [{ kind := .openParen }, { kind := .identifier, identifierLike := true },
        { kind := .openAngle }, { kind := .identifier }, { kind := .closeAngle },
        { kind := .question }, { kind := .closeParen }, { kind := .dot },
        { kind := .openParen }, { kind := .closeParen }, { kind := .arrow },
        { kind := .identifier }, { kind := .assign }]) 0 22 with
    | (.found 19, []) => true
    | _ => false) = true := by decide

end TypeArguments.FFI

end
end

section
namespace ParserProofs.Tests.ControlFlowBlocksWire

open ParserProofs.Runtime.ControlFlowBlocks

-- Malformed and empty wire inputs, including a maximal declared count.
#guard (run ⟨#[]⟩).output == #[0, 0]
#guard (run ⟨#[0]⟩).output == #[0, 0]
#guard (run ⟨#[2, 1, 0]⟩).output == #[0, 0]
#guard (run ⟨#[0, 0, 0]⟩).output == #[0, 0]
#guard (run ⟨#[18446744073709551615]⟩).output == #[0, 0]
-- Preserve branch-target order, duplicate-target suppression and last duplicate label.
#guard (run ⟨#[1, 0, 0]⟩).output == #[1, 0, 0]
#guard (run ⟨#[2, 3, 8, 1, 8]⟩).output == #[2, 1, 0, 1, 0, 1]
#guard (run ⟨#[3, 3, 7, 0, 0, 1, 7]⟩).output == #[3, 3, 0, 1, 2, 0, 2, 0, 1, 1, 2]
#guard (run ⟨#[4, 1, 9, 3, 9, 1, 9, 4, 0]⟩).output == #[2, 1, 0, 0, 1, 1, 0, 1]
#guard (run ⟨#[3, 2, 99, 0, 0, 4, 0]⟩).output == #[2, 0, 0, 1, 1]
#guard (run ⟨#[3, 3, 99, 0, 0, 4, 0]⟩).output == #[2, 1, 0, 1, 1, 0, 1]
#guard (run ⟨#[3, 4, 0, 1, 5, 2, 5]⟩).output == #[2, 1, 0, 1, 1, 1, 1]
#guard (run ⟨#[4, 1, 5, 0, 0, 1, 5, 2, 5]⟩).output == #[2, 2, 0, 0, 1, 1, 0, 1, 1, 1]
#guard (run ⟨#[3, 5, 8, 99, 123, 1, 7]⟩).output == #[2, 1, 0, 0, 1, 0, 1]

end ParserProofs.Tests.ControlFlowBlocksWire
end
