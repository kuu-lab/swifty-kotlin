/-
KUU-4767: Lean model of postfix suffix start recognition and the token-level
dispatch performed by `parsePostfixSuffixes`.

Swift encodes the ordinary `LeanParser.TokenCode` in bits 0-9, sets bit 10 for
a token accepted by `TokenKind.isLabelName`, and uses the feature-local values
2001/2002 for `++`/`--` (which otherwise share the generic `other` token code).
Missing lookahead is encoded as `nonToken` (80).
-/
namespace ParserProofs

inductive PFToken where
  | question | openAngle | openParen | openBrace | openBracket
  | plusPlus | minusMinus | bangBang | doubleColon | dot | questionDot
  | label | at | other | nonToken
deriving Repr, DecidableEq

inductive PFAction where
  | nullableReference | typeArguments | call | trailingLambda | indexedAccess
  | incrementDecrement | nullAssert | callableReference | memberAccess
  | safeMemberAccess | labeledTrailingLambda | stop
deriving Repr, DecidableEq

def pfEncodeAction : PFAction → Nat
  | .nullableReference => 1
  | .typeArguments => 2
  | .call => 3
  | .trailingLambda => 4
  | .indexedAccess => 5
  | .incrementDecrement => 6
  | .nullAssert => 7
  | .callableReference => 8
  | .memberAccess => 9
  | .safeMemberAccess => 10
  | .labeledTrailingLambda => 11
  | .stop => 12

def pfBase (word : Nat) : Nat := word % 1024
def pfHasLabelFlag (word : Nat) : Bool := (word / 1024) % 2 == 1

/-- Decode one Swift feature word into the finite token class used by the
    dispatch model. Every unrelated token is collapsed into `other`. -/
def pfDecode (word : Nat) : PFToken :=
  if word == 2001 then .plusPlus
  else if word == 2002 then .minusMinus
  else if pfHasLabelFlag word then .label
  else match pfBase word with
    | 23 => .question
    | 1 => .openAngle
    | 6 => .openParen
    | 10 => .openBrace
    | 8 => .openBracket
    | 31 => .bangBang
    | 25 => .doubleColon
    | 4 => .dot
    | 24 => .questionDot
    | 3 => .at
    | 80 => .nonToken
    | _ => .other

/-- Token-level dispatch of one postfix-loop iteration. Only the start and
    branch selection are modeled here; Swift still constructs each AST node. -/
def pfDispatchTokens (current next third : PFToken) : PFAction :=
  match current with
  | .question => .nullableReference
  | .openAngle => .typeArguments
  | .openParen => .call
  | .openBrace => .trailingLambda
  | .openBracket => .indexedAccess
  | .plusPlus | .minusMinus => .incrementDecrement
  | .bangBang => .nullAssert
  | .doubleColon => .callableReference
  | .dot => .memberAccess
  | .questionDot => .safeMemberAccess
  | .label =>
    if next == .at && third == .openBrace then .labeledTrailingLambda else .stop
  | .at | .other | .nonToken => .stop

def pfDispatchWords (current next third : Nat) : PFAction :=
  pfDispatchTokens (pfDecode current) (pfDecode next) (pfDecode third)

/-- Whether this action is a suffix start for the legacy
    `isPostfixSuffixStart` predicate. Nullable-type callable-reference
    continuations and label-lookahead-only trails intentionally do not count. -/
def pfIsSuffixStart : PFAction → Bool
  | .typeArguments | .call | .trailingLambda | .indexedAccess
  | .incrementDecrement | .nullAssert | .callableReference
  | .memberAccess | .safeMemberAccess => true
  | _ => false

-- Decode agreement for the Swift token-code numbering.
theorem pf_decode_open_paren : pfDecode 6 = .openParen := rfl
theorem pf_decode_open_bracket : pfDecode 8 = .openBracket := rfl
theorem pf_decode_open_brace : pfDecode 10 = .openBrace := rfl
theorem pf_decode_open_angle : pfDecode 1 = .openAngle := rfl
theorem pf_decode_dot : pfDecode 4 = .dot := rfl
theorem pf_decode_question_dot : pfDecode 24 = .questionDot := rfl
theorem pf_decode_double_colon : pfDecode 25 = .doubleColon := rfl
theorem pf_decode_bang_bang : pfDecode 31 = .bangBang := rfl
theorem pf_decode_plus_plus : pfDecode 2001 = .plusPlus := rfl
theorem pf_decode_minus_minus : pfDecode 2002 = .minusMinus := rfl
theorem pf_decode_non_token : pfDecode 80 = .nonToken := rfl
theorem pf_decode_label : pfDecode (19 + 1024) = .label := rfl

-- Required postfix branches are selected from their head tokens.
theorem pf_call_dispatched (next third : PFToken) :
    pfDispatchTokens .openParen next third = .call := rfl

theorem pf_index_dispatched (next third : PFToken) :
    pfDispatchTokens .openBracket next third = .indexedAccess := rfl

theorem pf_member_dispatched (next third : PFToken) :
    pfDispatchTokens .dot next third = .memberAccess := rfl

theorem pf_safe_member_dispatched (next third : PFToken) :
    pfDispatchTokens .questionDot next third = .safeMemberAccess := rfl

theorem pf_type_arguments_dispatched (next third : PFToken) :
    pfDispatchTokens .openAngle next third = .typeArguments := rfl

theorem pf_nullable_reference_dispatched (next third : PFToken) :
    pfDispatchTokens .question next third = .nullableReference := rfl

theorem pf_trailing_lambda_dispatched (next third : PFToken) :
    pfDispatchTokens .openBrace next third = .trailingLambda := rfl

theorem pf_labeled_trailing_lambda_dispatched :
    pfDispatchTokens .label .at .openBrace = .labeledTrailingLambda := rfl

-- Tokens outside the postfix grammar stop the loop.
theorem pf_other_stops (next third : PFToken) :
    pfDispatchTokens .other next third = .stop := rfl

theorem pf_non_token_stops (next third : PFToken) :
    pfDispatchTokens .nonToken next third = .stop := rfl

theorem pf_at_stops (next third : PFToken) :
    pfDispatchTokens .at next third = .stop := rfl

/-- A label-like token is a postfix continuation only in the exact
    `name @ {` labeled trailing-lambda lookahead. -/
theorem pf_label_without_lambda_lookahead_stops (next third : PFToken)
    (h : ¬(next = .at ∧ third = .openBrace)) :
    pfDispatchTokens .label next third = .stop := by
  cases next <;> cases third <;> simp [pfDispatchTokens] at h ⊢

theorem pf_semicolon_word_stops :
    pfDispatchWords 29 80 80 = .stop := rfl

theorem pf_eof_word_stops :
    pfDispatchWords 18 80 80 = .stop := rfl

/-- The legacy start predicate accepts every postfix suffix head required by
    the parser loop. -/
theorem pf_suffix_start_table :
    pfIsSuffixStart .typeArguments = true ∧
    pfIsSuffixStart .call = true ∧
    pfIsSuffixStart .trailingLambda = true ∧
    pfIsSuffixStart .indexedAccess = true ∧
    pfIsSuffixStart .incrementDecrement = true ∧
    pfIsSuffixStart .nullAssert = true ∧
    pfIsSuffixStart .callableReference = true ∧
    pfIsSuffixStart .memberAccess = true ∧
    pfIsSuffixStart .safeMemberAccess = true := by
  native_decide

/-- The same legacy predicate rejects the parser-loop-only branches and stop. -/
theorem pf_non_start_table :
    pfIsSuffixStart .nullableReference = false ∧
    pfIsSuffixStart .labeledTrailingLambda = false ∧
    pfIsSuffixStart .stop = false := by
  native_decide

end ParserProofs
