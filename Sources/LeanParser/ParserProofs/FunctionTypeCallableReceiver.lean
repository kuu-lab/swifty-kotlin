/-
KUU-4768: Lean model of the function-type callable-reference receiver
lookahead formerly implemented by
`looksLikeFunctionTypeCallableReferenceReceiver`.

Per-token input words are single-bit tags:
  1 `(`, 2 `)`, 4 `{`, 8 `}`, 16 `<`, 32 `>`, 64 `->`,
  128 `?`, 256 `::`, 0 anything else.
-/
namespace ParserProofs

inductive FTCRToken where
  | lParen | rParen | lBrace | rBrace | lessThan | greaterThan
  | arrow | question | doubleColon | other
deriving Repr, DecidableEq

def ftcrLParen : Nat := 1
def ftcrRParen : Nat := 2
def ftcrLBrace : Nat := 4
def ftcrRBrace : Nat := 8
def ftcrLessThan : Nat := 16
def ftcrGreaterThan : Nat := 32
def ftcrArrow : Nat := 64
def ftcrQuestion : Nat := 128
def ftcrDoubleColon : Nat := 256

def ftcrDecode (word : Nat) : FTCRToken :=
  if word == ftcrLParen then .lParen
  else if word == ftcrRParen then .rParen
  else if word == ftcrLBrace then .lBrace
  else if word == ftcrRBrace then .rBrace
  else if word == ftcrLessThan then .lessThan
  else if word == ftcrGreaterThan then .greaterThan
  else if word == ftcrArrow then .arrow
  else if word == ftcrQuestion then .question
  else if word == ftcrDoubleColon then .doubleColon
  else .other

structure FTCRState where
  parenDepth : Nat
  braceDepth : Nat
  typeArgumentDepth : Nat
  hasFunctionArrow : Bool
deriving Repr, DecidableEq

def FTCRState.initialAfterOpen : FTCRState := ⟨1, 0, 0, false⟩

def ftcrStep (state : FTCRState) : FTCRToken → FTCRState
  | .lParen => { state with parenDepth := state.parenDepth + 1 }
  | .rParen => { state with parenDepth := state.parenDepth - 1 }
  | .lBrace => { state with braceDepth := state.braceDepth + 1 }
  | .rBrace => { state with braceDepth := state.braceDepth - 1 }
  | .lessThan =>
    if state.braceDepth == 0 then
      { state with typeArgumentDepth := state.typeArgumentDepth + 1 }
    else state
  | .greaterThan =>
    if state.typeArgumentDepth > 0 then
      { state with typeArgumentDepth := state.typeArgumentDepth - 1 }
    else state
  | .arrow =>
    if state.braceDepth == 0 && state.typeArgumentDepth == 0 then
      { state with hasFunctionArrow := true }
    else state
  | .question | .doubleColon | .other => state

structure FTCROutcome where
  closed : Bool
  closeIndex : Nat
  remaining : List FTCRToken
  state : FTCRState
deriving Repr, DecidableEq

/-- Scan after the opening parenthesis. `position` is the offset of the
    current token relative to that opening parenthesis. -/
def ftcrScanTail : List FTCRToken → FTCRState → Nat → FTCROutcome
  | [], state, position => ⟨false, position, [], state⟩
  | token :: rest, state, position =>
    let next := ftcrStep state token
    match token with
    | .rParen =>
      if next.parenDepth == 0 then
        ⟨true, position, rest, next⟩
      else
        ftcrScanTail rest next (position + 1)
    | _ =>
      ftcrScanTail rest next (position + 1)

def ftcrScanTokens (tokens : List FTCRToken) : Bool × Nat :=
  match tokens with
  | .lParen :: rest =>
    let outcome := ftcrScanTail rest FTCRState.initialAfterOpen 1
    if !outcome.closed then
      (false, outcome.closeIndex)
    else
      let remainingAfterQuestion := match outcome.remaining with
        | .question :: tail => tail
        | _ => outcome.remaining
      let followedByDoubleColon := match remainingAfterQuestion with
        | .doubleColon :: _ => true
        | _ => false
      (outcome.state.hasFunctionArrow && followedByDoubleColon, outcome.closeIndex)
  | _ => (false, 0)

def ftcrScanWords (words : List Nat) : Bool × Nat :=
  ftcrScanTokens (words.map ftcrDecode)

theorem ftcr_accepts_plain_function_type :
    ftcrScanWords [ftcrLParen, ftcrArrow, ftcrRParen, ftcrDoubleColon] = (true, 2) := by
  native_decide

theorem ftcr_accepts_nullable_function_type :
    ftcrScanWords [ftcrLParen, ftcrArrow, ftcrRParen, ftcrQuestion, ftcrDoubleColon] = (true, 2) := by
  native_decide

theorem ftcr_rejects_missing_arrow :
    ftcrScanWords [ftcrLParen, ftcrRParen, ftcrDoubleColon] = (false, 1) := by
  native_decide

theorem ftcr_rejects_missing_double_colon :
    ftcrScanWords [ftcrLParen, ftcrArrow, ftcrRParen, 0] = (false, 2) := by
  native_decide

theorem ftcr_rejects_arrow_inside_type_argument :
    ftcrScanWords [ftcrLParen, ftcrLessThan, ftcrArrow, ftcrGreaterThan, ftcrRParen, ftcrDoubleColon] = (false, 4) := by
  native_decide

theorem ftcr_accepts_outer_arrow_after_nested_type_argument :
    ftcrScanWords [ftcrLParen, ftcrLessThan, ftcrArrow, ftcrGreaterThan, ftcrArrow, ftcrRParen, ftcrDoubleColon] = (true, 5) := by
  native_decide

theorem ftcr_rejects_arrow_inside_braces :
    ftcrScanWords [ftcrLParen, ftcrLBrace, ftcrArrow, ftcrRBrace, ftcrRParen, ftcrDoubleColon] = (false, 4) := by
  native_decide

theorem ftcr_accepts_nested_parenthesized_type :
    ftcrScanWords [ftcrLParen, ftcrLParen, 0, ftcrRParen, ftcrArrow, ftcrRParen, ftcrDoubleColon] = (true, 5) := by
  native_decide

theorem ftcr_rejects_eof_before_close :
    ftcrScanWords [ftcrLParen, ftcrArrow] = (false, 2) := by
  native_decide

theorem ftcr_rejects_non_parenthesized_start :
    ftcrScanWords [ftcrArrow, ftcrRParen, ftcrDoubleColon] = (false, 0) := by
  native_decide

end ParserProofs
