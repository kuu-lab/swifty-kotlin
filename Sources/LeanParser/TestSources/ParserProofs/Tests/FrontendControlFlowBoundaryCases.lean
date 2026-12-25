import ParserProofs.FrontendControlFlow
import ParserProofs.Runtime.FrontendOperatorsRuntime
import ParserProofs.Runtime.FrontendControlFlowRuntime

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
#eval decide (ptsPreAction {
  allowPropertyDelegation := true
  atTopLevel := true
  angleZero := true
  explicitBackingFieldStart := true
} = .break)

#eval decide (ptsPreAction {
  stopsAtFunctionDelegation := true
  atTopLevel := true
  tokAt := true
  expectsTypeName := true
  annotationComplete := true
} = .consumeFunctionAnnotation)

#eval decide (ptsPreAction {
  stopsAtFunctionDelegation := true
  atTopLevel := true
  tokCompanion := true
  nextObject := true
} = .returnImmediately)

#eval decide (ptsPreAction {
  stopsAtFunctionDelegation := true
  atTopLevel := true
  tokBy := true
} = .stopUnexpectedBy)

#eval decide (ptsPreAction {
  atTopLevel := true
  shouldStop := true
  genuineDeclarationBoundary := true
} = .break)

#eval decide (ptsPreAction {
  atTopLevel := true
  tokAt := true
  annotationComplete := true
} = .consumeGenericAnnotation)

#eval decide (ptsPreAction {
  atTopLevel := true
  tokLBrace := true
  allowClassDelegation := true
  sawSupertypeColon := true
  delegateBraceContinues := true
} = .consumeDelegateBrace)

#eval decide (ptsPreAction {
  atTopLevel := true
  tokLBrace := true
  inBlock := true
} = .parseInnerBlock)

#eval decide (ptsPreAction {
  atTopLevel := true
  tokLBrace := true
} = .parseOuterBlock)

#eval decide (ptsPreAction {} = .consumeToken)

-- Post-consumption newline priority.
#eval decide (ptsPostAction {
  tokSemicolon := true
  atTopLevel := true
} = .break)

#eval decide (ptsPostAction {
  nextLeadingNewline := true
  postConsumeStillGrouped := true
} = .continue)

#eval decide (ptsPostAction {
  nextLeadingNewline := true
  continuesAfterConsumed := true
} = .continue)

#eval decide (ptsPostAction {
  nextLeadingNewline := true
  continuesAfterConsumed := true
  startsGenuineDeclaration := true
} = .break)

#eval decide (ptsPostAction {
  nextLeadingNewline := true
  continuesBeforeNext := true
} = .continue)

#eval decide (ptsPostAction {
  nextLeadingNewline := true
  allowDeclarationAssignment := true
  nextAssign := true
} = .continue)

#eval decide (ptsPostAction {
  nextLeadingNewline := true
  allowDeclaredTypeColon := true
  nextColon := true
} = .continue)

#eval decide (ptsPostAction {
  nextLeadingNewline := true
  allowDeclaredTypeColon := true
  sawByKeyword := true
  nextColon := true
} = .break)

#eval decide (ptsPostAction {
  nextLeadingNewline := true
  allowDeclaredTypeColon := true
  sawByKeyword := true
  lastConsumedObject := true
  nextColon := true
} = .continue)

#eval decide (ptsPostAction {
  nextLeadingNewline := true
  consumedContextClause := true
  anonymousFunctionStart := true
} = .continue)

#eval decide (ptsPostAction {
  nextLeadingNewline := true
} = .break)

-- Final progress fallback.
#eval decide (ptsFinalAction {} = .forceConsume)
#eval decide (ptsFinalAction { progress := true } = .none)
#eval decide (ptsFinalAction { shouldStop := true } = .none)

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
