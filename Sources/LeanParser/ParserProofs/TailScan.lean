/-
KUU-4774: Lean port of the branch, stop, newline-continuation, and
progress decisions in `KotlinParser.parseTail`.

The Swift parser still owns token consumption, recursive block parsing, CST
node construction, and diagnostics.  This module composes the existing Lean
lookahead verdicts (encoded here as oracle bits) with the small amount of
tail-scan state needed to choose the next control-flow action.

Token bits (word 1):
  0 `@`, 1 `=`, 2 `:`, 3 `by`, 4 `this`, 5 `companion`, 6 `object`,
  7 `{`, 8 `;`, 9 `where`, 10 leading newline, 11 `.`, 12 `?.`,
  13 `try`, 14 eof
The same encoding is used for the next token (word 2); only the fields
needed by a given mode are meaningful.

State bits (word 3):
  0 inBlock, 1 allowsDeclarationAssignment, 2 allowsClassHeaderColon,
  3 allowsClassDelegation, 4 allowsWhereClauseContinuation,
  5 allowsFunctionWhereClause, 6 allowsPropertyDelegation,
  7 allowsDeclaredTypeColon, 8 stopsAtFunctionDelegation,
  9 sawAssignment, 10 sawSupertypeColon, 11 sawByKeyword,
  12 sawTryKeyword, 13 functionTypeNameAfterAnnotation,
  14 childrenNonEmpty, 15 progress, 16 atTopLevel, 17 angleZero,
  18 lastConsumedDot, 19 lastConsumedQuestionDot, 20 lastConsumedObject,
  21 expectsTypeName, 22 canStartTypeName, 23 annotationComplete,
  24 postConsumeStillGrouped

Oracle bits (word 4), all produced by existing Lean parser decisions:
  0 explicitBackingFieldStart, 1 continuesAfterPreviousToken,
  2 endsWithPendingInfixOperator, 3 endsWithControlFlowCondition,
  4 shouldStopStatementBefore, 5 objectExpressionStart,
  6 genuineDeclarationBoundary, 7 startsGenuineDeclaration,
  8 delegateBraceContinues, 9 continuesExpressionAfterConsumedToken,
  10 continuesExpressionBeforeNextToken, 11 consumedTokensEndWithContextClause,
  12 anonymousFunctionExpressionStart
-/
namespace ParserProofs

inductive PTSAction where
  | none
  | break
  | stopUnexpectedBy
  | consumeFunctionAnnotation
  | consumeGenericAnnotation
  | consumeDelegateBrace
  | parseInnerBlock
  | parseOuterBlock
  | consumeToken
  | continue
  | returnImmediately
  | forceConsume
deriving Repr, DecidableEq

def ptsEncodeAction : PTSAction → Nat
  | .none => 0
  | .break => 1
  | .stopUnexpectedBy => 2
  | .consumeFunctionAnnotation => 3
  | .consumeGenericAnnotation => 4
  | .consumeDelegateBrace => 5
  | .parseInnerBlock => 6
  | .parseOuterBlock => 7
  | .consumeToken => 8
  | .continue => 9
  | .returnImmediately => 10
  | .forceConsume => 11

structure PTSInput where
  tokAt : Bool := false
  tokAssign : Bool := false
  tokColon : Bool := false
  tokBy : Bool := false
  tokThis : Bool := false
  tokCompanion : Bool := false
  tokObject : Bool := false
  tokLBrace : Bool := false
  tokSemicolon : Bool := false
  tokWhere : Bool := false
  tokLeadingNewline : Bool := false
  nextObject : Bool := false
  nextAssign : Bool := false
  nextColon : Bool := false
  nextBy : Bool := false
  nextWhere : Bool := false
  nextLeadingNewline : Bool := false
  inBlock : Bool := false
  allowDeclarationAssignment : Bool := false
  allowClassHeaderColon : Bool := false
  allowClassDelegation : Bool := false
  allowWhereClauseContinuation : Bool := false
  allowFunctionWhereClause : Bool := false
  allowPropertyDelegation : Bool := false
  allowDeclaredTypeColon : Bool := false
  stopsAtFunctionDelegation : Bool := false
  sawAssignment : Bool := false
  sawSupertypeColon : Bool := false
  sawByKeyword : Bool := false
  functionTypeNameAfterAnnotation : Bool := false
  childrenNonEmpty : Bool := false
  progress : Bool := false
  atTopLevel : Bool := false
  angleZero : Bool := false
  lastConsumedDot : Bool := false
  lastConsumedQuestionDot : Bool := false
  lastConsumedObject : Bool := false
  expectsTypeName : Bool := false
  canStartTypeName : Bool := false
  annotationComplete : Bool := false
  postConsumeStillGrouped : Bool := false
  explicitBackingFieldStart : Bool := false
  continuesAfterPreviousToken : Bool := false
  endsWithPendingInfix : Bool := false
  endsWithControlFlowCondition : Bool := false
  shouldStop : Bool := false
  objectExpressionStart : Bool := false
  genuineDeclarationBoundary : Bool := false
  startsGenuineDeclaration : Bool := false
  delegateBraceContinues : Bool := false
  continuesAfterConsumed : Bool := false
  continuesBeforeNext : Bool := false
  consumedContextClause : Bool := false
  anonymousFunctionStart : Bool := false
deriving Repr, DecidableEq

def ptsBackingFieldStop (i : PTSInput) : Bool :=
  i.allowPropertyDelegation && i.atTopLevel && i.angleZero &&
    !i.sawAssignment && i.explicitBackingFieldStart &&
    !i.lastConsumedDot && !i.lastConsumedQuestionDot

def ptsFunctionAnnotation (i : PTSInput) : Bool :=
  i.stopsAtFunctionDelegation && i.atTopLevel && !i.sawAssignment &&
    i.tokAt && i.expectsTypeName && i.annotationComplete

def ptsCompanionBoundary (i : PTSInput) : Bool :=
  i.stopsAtFunctionDelegation && i.atTopLevel && !i.sawAssignment &&
    !i.expectsTypeName && i.tokCompanion && i.nextObject

def ptsUnexpectedBy (i : PTSInput) : Bool :=
  i.stopsAtFunctionDelegation && i.atTopLevel && !i.sawAssignment &&
    i.tokBy && !i.canStartTypeName

def ptsThisNewlineStop (i : PTSInput) : Bool :=
  !i.inBlock && i.childrenNonEmpty && i.atTopLevel &&
    i.tokLeadingNewline && i.tokThis &&
    !i.continuesAfterPreviousToken &&
    !i.endsWithPendingInfix && !i.endsWithControlFlowCondition

def ptsDeclarationBoundaryStop (i : PTSInput) : Bool :=
  i.atTopLevel && i.shouldStop && !i.objectExpressionStart &&
    i.genuineDeclarationBoundary

def ptsGenericAnnotation (i : PTSInput) : Bool :=
  i.atTopLevel && i.tokAt && !i.startsGenuineDeclaration &&
    i.annotationComplete

def ptsDelegateBrace (i : PTSInput) : Bool :=
  i.tokLBrace && i.atTopLevel &&
    ((i.allowClassDelegation && i.sawSupertypeColon) ||
      (i.allowPropertyDelegation && i.sawAssignment)) &&
    i.delegateBraceContinues

def ptsInnerBlock (i : PTSInput) : Bool :=
  i.tokLBrace && i.inBlock && i.atTopLevel

def ptsOuterBlock (i : PTSInput) : Bool :=
  i.tokLBrace && i.atTopLevel

/-- Ordered pre-consumption decision.  This is the branch priority used by
    `parseTail`: explicit backing fields and function-signature boundaries
    win before generic declaration-boundary and brace handling. -/
def ptsPreAction (i : PTSInput) : PTSAction :=
  if ptsBackingFieldStop i then .break
  else if ptsFunctionAnnotation i then .consumeFunctionAnnotation
  else if ptsCompanionBoundary i then .returnImmediately
  else if ptsUnexpectedBy i then .stopUnexpectedBy
  else if ptsThisNewlineStop i then .break
  else if ptsDeclarationBoundaryStop i then .break
  else if ptsGenericAnnotation i then .consumeGenericAnnotation
  else if ptsDelegateBrace i then .consumeDelegateBrace
  else if ptsInnerBlock i then .parseInnerBlock
  else if ptsOuterBlock i then .parseOuterBlock
  else .consumeToken

def ptsConsumedTokenContinues (i : PTSInput) : Bool :=
  i.continuesAfterConsumed ||
    (i.allowFunctionWhereClause && !i.sawAssignment && i.tokWhere)

def ptsNextTokenContinues (i : PTSInput) : Bool :=
  i.continuesBeforeNext ||
    (i.allowDeclarationAssignment && !i.sawAssignment && i.nextAssign) ||
    (i.allowPropertyDelegation && !i.sawAssignment && i.nextBy) ||
    (i.allowFunctionWhereClause && !i.sawAssignment && i.nextWhere) ||
    (i.allowClassHeaderColon && i.nextColon) ||
    (i.allowDeclaredTypeColon && !i.sawAssignment &&
      (!i.sawByKeyword || i.lastConsumedObject) && i.nextColon) ||
    (i.allowClassDelegation && i.sawSupertypeColon && i.nextBy) ||
    (i.allowWhereClauseContinuation && i.nextWhere) ||
    i.endsWithPendingInfix || i.endsWithControlFlowCondition

def ptsContextFunctionContinues (i : PTSInput) : Bool :=
  i.consumedContextClause && i.anonymousFunctionStart

/-- Post-consumption decision.  Newline continuation deliberately gives the
    consumed token priority over the next token, and both expression
    continuations priority over the context-clause/anonymous-function case. -/
def ptsPostAction (i : PTSInput) : PTSAction :=
  if i.tokSemicolon && i.atTopLevel then .break
  else if !i.inBlock && i.nextLeadingNewline then
    if i.postConsumeStillGrouped then .continue
    else if ptsConsumedTokenContinues i then
      if i.startsGenuineDeclaration && !i.objectExpressionStart then .break
      else .continue
    else if ptsNextTokenContinues i then .continue
    else if ptsContextFunctionContinues i then .continue
    else .break
  else .continue

/-- End-of-loop progress decision.  A completely unproductive scan consumes
    one token unless the current token is already a statement stop. -/
def ptsFinalAction (i : PTSInput) : PTSAction :=
  if !i.progress && !i.shouldStop then .forceConsume else .none

/-- Actions whose contract consumes input or a parsed block. -/
def ptsActionMakesProgress : PTSAction → Bool
  | .consumeFunctionAnnotation => true
  | .consumeGenericAnnotation => true
  | .consumeDelegateBrace => true
  | .parseInnerBlock => true
  | .parseOuterBlock => true
  | .consumeToken => true
  | .forceConsume => true
  | _ => false

theorem pts_pre_backing_priority (i : PTSInput) (h : ptsBackingFieldStop i) :
    ptsPreAction i = .break := by
  simp [ptsPreAction, h]

theorem pts_pre_function_annotation_priority (i : PTSInput)
    (h0 : ¬ptsBackingFieldStop i) (h1 : ptsFunctionAnnotation i) :
    ptsPreAction i = .consumeFunctionAnnotation := by
  simp [ptsPreAction, h0, h1]

theorem pts_pre_declaration_boundary_stop (i : PTSInput)
    (h0 : ¬ptsBackingFieldStop i)
    (h1 : ¬ptsFunctionAnnotation i)
    (h2 : ¬ptsCompanionBoundary i)
    (h3 : ¬ptsUnexpectedBy i)
    (h4 : ¬ptsThisNewlineStop i)
    (h5 : ptsDeclarationBoundaryStop i) :
    ptsPreAction i = .break := by
  simp [ptsPreAction, h0, h1, h2, h3, h4, h5]

theorem pts_pre_delegate_brace_before_block (i : PTSInput)
    (h0 : ¬ptsBackingFieldStop i)
    (h1 : ¬ptsFunctionAnnotation i)
    (h2 : ¬ptsCompanionBoundary i)
    (h3 : ¬ptsUnexpectedBy i)
    (h4 : ¬ptsThisNewlineStop i)
    (h5 : ¬ptsDeclarationBoundaryStop i)
    (h6 : ¬ptsGenericAnnotation i)
    (h7 : ptsDelegateBrace i) :
    ptsPreAction i = .consumeDelegateBrace := by
  simp [ptsPreAction, h0, h1, h2, h3, h4, h5, h6, h7]

theorem pts_pre_block_priority (i : PTSInput)
    (h0 : ¬ptsBackingFieldStop i)
    (h1 : ¬ptsFunctionAnnotation i)
    (h2 : ¬ptsCompanionBoundary i)
    (h3 : ¬ptsUnexpectedBy i)
    (h4 : ¬ptsThisNewlineStop i)
    (h5 : ¬ptsDeclarationBoundaryStop i)
    (h6 : ¬ptsGenericAnnotation i)
    (h7 : ¬ptsDelegateBrace i)
    (h8 : ptsInnerBlock i) :
    ptsPreAction i = .parseInnerBlock := by
  simp [ptsPreAction, h0, h1, h2, h3, h4, h5, h6, h7, h8]

theorem pts_pre_default_consumes (i : PTSInput)
    (h0 : ¬ptsBackingFieldStop i)
    (h1 : ¬ptsFunctionAnnotation i)
    (h2 : ¬ptsCompanionBoundary i)
    (h3 : ¬ptsUnexpectedBy i)
    (h4 : ¬ptsThisNewlineStop i)
    (h5 : ¬ptsDeclarationBoundaryStop i)
    (h6 : ¬ptsGenericAnnotation i)
    (h7 : ¬ptsDelegateBrace i)
    (h8 : ¬ptsInnerBlock i)
    (h9 : ¬ptsOuterBlock i) :
    ptsPreAction i = .consumeToken := by
  simp [ptsPreAction, h0, h1, h2, h3, h4, h5, h6, h7, h8, h9]

/-- The default pre-loop action consumes one token, so a non-stopping scan
    always makes progress. -/
theorem pts_pre_default_progress (i : PTSInput)
    (h : ptsPreAction i = .consumeToken) :
    ptsActionMakesProgress (ptsPreAction i) := by
  simp [h, ptsActionMakesProgress]

/-- Block actions consume at least the opening brace through the recursive
    Swift parser, so they also satisfy the loop-progress contract. -/
theorem pts_pre_block_progress (i : PTSInput) :
    ptsPreAction i = .parseInnerBlock → ptsActionMakesProgress (ptsPreAction i) := by
  intro h
  simp [h, ptsActionMakesProgress]

theorem pts_post_semicolon_stops (i : PTSInput)
    (hsemi : i.tokSemicolon) (htop : i.atTopLevel) :
    ptsPostAction i = .break := by
  simp [ptsPostAction, hsemi, htop]

theorem pts_post_grouped_newline_continues (i : PTSInput)
    (hsemi : ¬(i.tokSemicolon && i.atTopLevel))
    (hin : ¬i.inBlock) (hnl : i.nextLeadingNewline) (hgroup : i.postConsumeStillGrouped) :
    ptsPostAction i = .continue := by
  simp [ptsPostAction, hsemi, hin, hnl, hgroup]

theorem pts_post_consumed_continuation_priority (i : PTSInput)
    (hsemi : ¬(i.tokSemicolon && i.atTopLevel))
    (hin : ¬i.inBlock) (hnl : i.nextLeadingNewline)
    (hgroup : ¬i.postConsumeStillGrouped)
    (hcont : ptsConsumedTokenContinues i)
    (hdecl : ¬(i.startsGenuineDeclaration && !i.objectExpressionStart)) :
    ptsPostAction i = .continue := by
  simp [ptsPostAction, hsemi, hin, hnl, hgroup, hcont, hdecl]

theorem pts_post_consumed_continuation_declaration_stops (i : PTSInput)
    (hsemi : ¬(i.tokSemicolon && i.atTopLevel))
    (hin : ¬i.inBlock) (hnl : i.nextLeadingNewline)
    (hgroup : ¬i.postConsumeStillGrouped)
    (hcont : ptsConsumedTokenContinues i)
    (hdecl : i.startsGenuineDeclaration && !i.objectExpressionStart) :
    ptsPostAction i = .break := by
  simp [ptsPostAction, hsemi, hin, hnl, hgroup, hcont, hdecl]

theorem pts_post_next_token_continuation (i : PTSInput)
    (hsemi : ¬(i.tokSemicolon && i.atTopLevel))
    (hin : ¬i.inBlock) (hnl : i.nextLeadingNewline)
    (hgroup : ¬i.postConsumeStillGrouped)
    (hconsumed : ¬ptsConsumedTokenContinues i)
    (hnext : ptsNextTokenContinues i) :
    ptsPostAction i = .continue := by
  simp [ptsPostAction, hsemi, hin, hnl, hgroup, hconsumed, hnext]

theorem pts_post_hard_newline_stops (i : PTSInput)
    (hsemi : ¬(i.tokSemicolon && i.atTopLevel))
    (hin : ¬i.inBlock) (hnl : i.nextLeadingNewline)
    (hgroup : ¬i.postConsumeStillGrouped)
    (hconsumed : ¬ptsConsumedTokenContinues i)
    (hnext : ¬ptsNextTokenContinues i)
    (hcontext : ¬ptsContextFunctionContinues i) :
    ptsPostAction i = .break := by
  simp [ptsPostAction, hsemi, hin, hnl, hgroup, hconsumed, hnext, hcontext]

theorem pts_final_force_only_without_progress (i : PTSInput) :
    ptsFinalAction i = .forceConsume ↔ !i.progress && !i.shouldStop := by
  unfold ptsFinalAction
  split <;> simp_all

theorem pts_final_progress_is_noop (i : PTSInput) (h : i.progress) :
    ptsFinalAction i = .none := by
  simp [ptsFinalAction, h]

/-- Decode the FFI bit packing into the structured decision input. -/
def ptsBit (word bit : Nat) : Bool :=
  (word / (2 ^ bit)) % 2 == 1

def ptsDecodeInput (token next state oracle : Nat) : PTSInput := {
  tokAt := ptsBit token 0
  tokAssign := ptsBit token 1
  tokColon := ptsBit token 2
  tokBy := ptsBit token 3
  tokThis := ptsBit token 4
  tokCompanion := ptsBit token 5
  tokObject := ptsBit token 6
  tokLBrace := ptsBit token 7
  tokSemicolon := ptsBit token 8
  tokWhere := ptsBit token 9
  tokLeadingNewline := ptsBit token 10
  nextObject := ptsBit next 6
  nextAssign := ptsBit next 1
  nextColon := ptsBit next 2
  nextBy := ptsBit next 3
  nextWhere := ptsBit next 9
  nextLeadingNewline := ptsBit next 10
  inBlock := ptsBit state 0
  allowDeclarationAssignment := ptsBit state 1
  allowClassHeaderColon := ptsBit state 2
  allowClassDelegation := ptsBit state 3
  allowWhereClauseContinuation := ptsBit state 4
  allowFunctionWhereClause := ptsBit state 5
  allowPropertyDelegation := ptsBit state 6
  allowDeclaredTypeColon := ptsBit state 7
  stopsAtFunctionDelegation := ptsBit state 8
  sawAssignment := ptsBit state 9
  sawSupertypeColon := ptsBit state 10
  sawByKeyword := ptsBit state 11
  functionTypeNameAfterAnnotation := ptsBit state 13
  childrenNonEmpty := ptsBit state 14
  progress := ptsBit state 15
  atTopLevel := ptsBit state 16
  angleZero := ptsBit state 17
  lastConsumedDot := ptsBit state 18
  lastConsumedQuestionDot := ptsBit state 19
  lastConsumedObject := ptsBit state 20
  expectsTypeName := ptsBit state 21
  canStartTypeName := ptsBit state 22
  annotationComplete := ptsBit state 23
  postConsumeStillGrouped := ptsBit state 24
  explicitBackingFieldStart := ptsBit oracle 0
  continuesAfterPreviousToken := ptsBit oracle 1
  endsWithPendingInfix := ptsBit oracle 2
  endsWithControlFlowCondition := ptsBit oracle 3
  shouldStop := ptsBit oracle 4
  objectExpressionStart := ptsBit oracle 5
  genuineDeclarationBoundary := ptsBit oracle 6
  startsGenuineDeclaration := ptsBit oracle 7
  delegateBraceContinues := ptsBit oracle 8
  continuesAfterConsumed := ptsBit oracle 9
  continuesBeforeNext := ptsBit oracle 10
  consumedContextClause := ptsBit oracle 11
  anonymousFunctionStart := ptsBit oracle 12
}

def ptsDecision (mode : Nat) (input : PTSInput) : PTSAction :=
  match mode with
  | 0 => ptsPreAction input
  | 1 => ptsPostAction input
  | 2 => ptsFinalAction input
  | _ => .none

theorem pts_decode_zero_is_default (token next oracle : Nat) :
    (ptsDecodeInput token next 0 oracle).inBlock = false := by
  rfl

end ParserProofs
