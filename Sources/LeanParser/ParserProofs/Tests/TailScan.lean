import ParserProofs.FrontendControlFlow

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
  native_decide

theorem pts_tail_newline_stop_instance :
    ptsPostAction { nextLeadingNewline := true } = .break := by
  native_decide

theorem pts_tail_progress_instance :
    ptsActionMakesProgress (ptsFinalAction {}) := by
  native_decide

end ParserProofs
