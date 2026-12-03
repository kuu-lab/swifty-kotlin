set_option warningAsError true

namespace ParserProofs.PostfixDispatch

inductive InputToken where
  | other | lParen | lBrace | lBracket | plusPlus | minusMinus | bangBang | doubleColon
  | dot | questionDot | lessThan | question | labelName | at | eof
  deriving DecidableEq

inductive Dispatch where
  | stop
  | questionCallableReference
  | typeArguments
  | call
  | trailingLambda
  | labeledTrailingLambda
  | indexedAccess
  | increment
  | decrement
  | nullAssert
  | callableReference
  | memberAccess
  | safeMemberAccess
  deriving DecidableEq

def inputFromCode : Nat → InputToken
  | 1 => .lParen
  | 2 => .lBrace
  | 3 => .lBracket
  | 4 => .plusPlus
  | 5 => .minusMinus
  | 6 => .bangBang
  | 7 => .doubleColon
  | 8 => .dot
  | 9 => .questionDot
  | 10 => .lessThan
  | 11 => .question
  | 12 => .labelName
  | 13 => .at
  | 14 => .eof
  | _ => .other

def dispatchCode : Dispatch → Nat
  | .stop => 0
  | .questionCallableReference => 1
  | .typeArguments => 2
  | .call => 3
  | .trailingLambda => 4
  | .labeledTrailingLambda => 5
  | .indexedAccess => 6
  | .increment => 7
  | .decrement => 8
  | .nullAssert => 9
  | .callableReference => 10
  | .memberAccess => 11
  | .safeMemberAccess => 12

def postfixDispatch (current next second : InputToken) : Dispatch :=
  match current with
  | .question => .questionCallableReference
  | .lessThan => .typeArguments
  | .lParen => .call
  | .lBrace => .trailingLambda
  | .labelName =>
    if next == .at && second == .lBrace then .labeledTrailingLambda else .stop
  | .lBracket => .indexedAccess
  | .plusPlus => .increment
  | .minusMinus => .decrement
  | .bangBang => .nullAssert
  | .doubleColon => .callableReference
  | .dot => .memberAccess
  | .questionDot => .safeMemberAccess
  | _ => .stop

def isPostfixSuffixStart (current : InputToken) : Bool :=
  match current with
  | .lParen | .lBrace | .lBracket | .plusPlus | .minusMinus | .bangBang
  | .doubleColon | .dot | .questionDot | .lessThan => true
  | _ => false

theorem directTokenDispatch (next second : InputToken) :
    postfixDispatch .question next second = .questionCallableReference ∧
    postfixDispatch .lessThan next second = .typeArguments ∧
    postfixDispatch .lParen next second = .call ∧
    postfixDispatch .lBrace next second = .trailingLambda ∧
    postfixDispatch .lBracket next second = .indexedAccess ∧
    postfixDispatch .plusPlus next second = .increment ∧
    postfixDispatch .minusMinus next second = .decrement ∧
    postfixDispatch .bangBang next second = .nullAssert ∧
    postfixDispatch .doubleColon next second = .callableReference ∧
    postfixDispatch .dot next second = .memberAccess ∧
    postfixDispatch .questionDot next second = .safeMemberAccess := by
  exact ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩

theorem labeledTrailingLambdaRequiresAtAndBrace (next second : InputToken)
    (notAt : next ≠ .at ∨ second ≠ .lBrace) :
    postfixDispatch .labelName next second = .stop := by
  cases next <;> cases second <;> simp [postfixDispatch] at notAt ⊢

theorem labeledTrailingLambdaWhenAtAndBrace :
    postfixDispatch .labelName .at .lBrace = .labeledTrailingLambda := rfl

theorem unlabeledTokensStop (next second : InputToken) :
    postfixDispatch .other next second = .stop ∧
      postfixDispatch .eof next second = .stop := by
  exact ⟨rfl, rfl⟩

theorem suffixStartMatchesLegacySet :
    isPostfixSuffixStart .lParen = true ∧
      isPostfixSuffixStart .lBrace = true ∧
      isPostfixSuffixStart .lBracket = true ∧
      isPostfixSuffixStart .plusPlus = true ∧
      isPostfixSuffixStart .minusMinus = true ∧
      isPostfixSuffixStart .bangBang = true ∧
      isPostfixSuffixStart .doubleColon = true ∧
      isPostfixSuffixStart .dot = true ∧
      isPostfixSuffixStart .questionDot = true ∧
      isPostfixSuffixStart .lessThan = true := by
  exact ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩

theorem nonSuffixTokensDoNotStart :
    isPostfixSuffixStart .question = false ∧
      isPostfixSuffixStart .labelName = false ∧
      isPostfixSuffixStart .at = false ∧
      isPostfixSuffixStart .eof = false ∧
      isPostfixSuffixStart .other = false := by
  exact ⟨rfl, rfl, rfl, rfl, rfl⟩

end ParserProofs.PostfixDispatch
