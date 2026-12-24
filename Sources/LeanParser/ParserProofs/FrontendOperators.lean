import ParserProofs.GeneratedEnumCodes
import ParserProofs.Runtime.TokenInput

set_option warningAsError true

namespace ParserProofs.BinaryOperators

inductive InputToken where
  | plus | minus | star | slash | percent | equalEqual | bangEqual | tripleEqual
  | notTripleEqual | lessThan | lessOrEqual | greaterThan | greaterOrEqual
  | ampAmp | barBar | questionColon | dotDot | dotDotLt | identifier | other | eof
  deriving DecidableEq

inductive IdentifierName where
  | none | downTo | step | other
  deriving DecidableEq

def inputFromCode : Nat → InputToken
  | 1 => .plus | 2 => .minus | 3 => .star | 4 => .slash | 5 => .percent
  | 6 => .equalEqual | 7 => .bangEqual | 8 => .tripleEqual | 9 => .notTripleEqual
  | 10 => .lessThan | 11 => .lessOrEqual | 12 => .greaterThan | 13 => .greaterOrEqual
  | 14 => .ampAmp | 15 => .barBar | 16 => .questionColon | 17 => .dotDot
  | 18 => .dotDotLt | 19 => .identifier | 20 => .eof | _ => .other

def identifierFromCode : Nat → IdentifierName
  | 1 => .downTo | 2 => .step | 3 => .other | _ => .none

def binaryOperator (token : InputToken) (identifier : IdentifierName) : Option BinaryOperator :=
  match token with
  | .plus => some .add
  | .minus => some .subtract
  | .star => some .multiply
  | .slash => some .divide
  | .percent => some .modulo
  | .equalEqual => some .equal
  | .bangEqual => some .notEqual
  | .tripleEqual => some .identityEqual
  | .notTripleEqual => some .notIdentityEqual
  | .lessThan => some .lessThan
  | .lessOrEqual => some .lessOrEqual
  | .greaterThan => some .greaterThan
  | .greaterOrEqual => some .greaterOrEqual
  | .ampAmp => some .logicalAnd
  | .barBar => some .logicalOr
  | .questionColon => some .elvis
  | .dotDot => some .rangeTo
  | .dotDotLt => some .rangeUntil
  | .identifier =>
    match identifier with
    | .downTo => some .downTo
    | .step => some .step
    | _ => none
  | _ => none

def precedence : BinaryOperator → Nat
  | .multiply | .divide | .modulo => 120
  | .add | .subtract => 110
  | .rangeTo | .rangeUntil => 100
  | .downTo | .step | .shl | .shr | .ushr | .bitwiseAnd | .bitwiseXor | .bitwiseOr => 95
  | .elvis => 90
  | .lessThan | .lessOrEqual | .greaterThan | .greaterOrEqual => 80
  | .equal | .notEqual | .identityEqual | .notIdentityEqual => 70
  | .logicalAnd => 60
  | .logicalOr => 50

def isRightAssociative : BinaryOperator → Bool
  | .elvis => true
  | _ => false

theorem symbolicOperatorsMatchLegacy :
    binaryOperator .plus .none = some .add ∧ binaryOperator .minus .none = some .subtract ∧
    binaryOperator .star .none = some .multiply ∧ binaryOperator .slash .none = some .divide ∧
    binaryOperator .percent .none = some .modulo ∧ binaryOperator .equalEqual .none = some .equal ∧
    binaryOperator .bangEqual .none = some .notEqual ∧ binaryOperator .tripleEqual .none = some .identityEqual ∧
    binaryOperator .notTripleEqual .none = some .notIdentityEqual ∧ binaryOperator .lessThan .none = some .lessThan ∧
    binaryOperator .lessOrEqual .none = some .lessOrEqual ∧ binaryOperator .greaterThan .none = some .greaterThan ∧
    binaryOperator .greaterOrEqual .none = some .greaterOrEqual ∧ binaryOperator .ampAmp .none = some .logicalAnd ∧
    binaryOperator .barBar .none = some .logicalOr ∧ binaryOperator .questionColon .none = some .elvis ∧
    binaryOperator .dotDot .none = some .rangeTo ∧ binaryOperator .dotDotLt .none = some .rangeUntil := by
  exact ⟨rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl⟩

theorem identifierOperatorsRequireExactNames :
    binaryOperator .identifier .downTo = some .downTo ∧
      binaryOperator .identifier .step = some .step ∧
      binaryOperator .identifier .other = none ∧
      binaryOperator .identifier .none = none := by
  exact ⟨rfl, rfl, rfl, rfl⟩

theorem nonOperatorsStop :
    binaryOperator .other .none = none ∧ binaryOperator .eof .none = none := by
  exact ⟨rfl, rfl⟩

theorem precedenceMatchesLegacyGroups :
    precedence .multiply = 120 ∧ precedence .divide = 120 ∧ precedence .modulo = 120 ∧
      precedence .add = 110 ∧ precedence .subtract = 110 ∧
      precedence .rangeTo = 100 ∧ precedence .rangeUntil = 100 ∧
      precedence .downTo = 95 ∧ precedence .step = 95 ∧ precedence .shl = 95 ∧
      precedence .elvis = 90 ∧ precedence .lessThan = 80 ∧ precedence .equal = 70 ∧
      precedence .logicalAnd = 60 ∧ precedence .logicalOr = 50 := by
  exact ⟨rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl,rfl⟩

theorem onlyElvisIsRightAssociative :
    isRightAssociative .elvis = true ∧ isRightAssociative .add = false ∧
      isRightAssociative .downTo = false ∧ isRightAssociative .logicalOr = false := by
  exact ⟨rfl, rfl, rfl, rfl⟩

end ParserProofs.BinaryOperators


namespace ParserProofs.CompoundAssignment

open TypeArguments.FFI

inductive Operator where
  | plus | minus | times | div | mod
  deriving DecidableEq

inductive ScanStep where
  | advance | stop | found (op : Operator)

def scanStep (depth : GroupDepth) (kind : Kind) : ScanStep :=
  if depth.paren != 0 || depth.bracket != 0 || depth.brace != 0 then .advance
  else
    match kind with
    | .assign => .stop
    | .plusAssign => .found .plus
    | .minusAssign => .found .minus
    | .starAssign => .found .times
    | .slashAssign => .found .div
    | .percentAssign => .found .mod
    | _ => .advance

def scan (input : Input) (index : Nat) (depth : GroupDepth) : Nat → Option (Nat × Operator)
  | 0 => none
  | fuel + 1 =>
    let kind := (input.get index).kind
    match scanStep depth kind with
    | .advance => scan input (index + 1) (depth.step kind) fuel
    | .stop => none
    | .found op => some (index, op)

theorem scanWithinBudget
    (hit : scan input index depth fuel = some (position, op)) :
    index ≤ position ∧ position < index + fuel := by
  induction fuel generalizing index depth with
  | zero => simp [scan] at hit
  | succ fuel ih =>
    simp only [scan] at hit
    split at hit
    · obtain ⟨lower, upper⟩ := ih hit
      omega
    · contradiction
    · cases hit
      omega

theorem plainAssignmentStopsScan
    (plain : (input.get index).kind = .assign) :
    scan input index {} (fuel + 1) = none := by
  simp [scan, plain, scanStep]

inductive LHS where
  | name | indexed | member | safeMember | call | thisRef | nullAssert | other

inductive Plan where
  | reject | name | indexed | member | safeMember | callResult | nullAssertedIndexed

def plan (lhs : LHS) (allowMemberAssign explicitCall hasTypeArguments hasArguments
    hasIndexedOperand : Bool) : Plan :=
  match lhs with
  | .name => .name
  | .indexed => .indexed
  | .member =>
    if explicitCall || hasArguments then .callResult
    else if allowMemberAssign && !hasTypeArguments then .member
    else .reject
  | .safeMember =>
    if explicitCall || hasArguments then .callResult
    else if hasTypeArguments then .reject
    else .safeMember
  | .call | .thisRef => .callResult
  | .nullAssert => if hasIndexedOperand then .nullAssertedIndexed else .callResult
  | .other => .reject

theorem explicitMemberCallKeepsCallResult :
    plan .member allowMemberAssign true hasTypeArguments hasArguments hasIndexedOperand = .callResult := by
  rfl

theorem disallowedMemberWriteIsRejected :
    plan .member false false hasTypeArguments false hasIndexedOperand = .reject := by
  rfl

theorem nullAssertedIndexKeepsIndexedWrite :
    plan .nullAssert allowMemberAssign explicitCall hasTypeArguments hasArguments true =
      .nullAssertedIndexed := by
  rfl

end ParserProofs.CompoundAssignment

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
  else match TypeArguments.FFI.Kind.ofCode (pfBase word) with
    | some .question => .question
    | some .openAngle => .openAngle
    | some .openParen => .openParen
    | some .openBrace => .openBrace
    | some .openBracket => .openBracket
    | some .bangBang => .bangBang
    | some .doubleColon => .doubleColon
    | some .dot => .dot
    | some .questionDot => .questionDot
    | some .at => .at
    | some .nonToken => .nonToken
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
  decide

/-- The same legacy predicate rejects the parser-loop-only branches and stop. -/
theorem pf_non_start_table :
    pfIsSuffixStart .nullableReference = false ∧
    pfIsSuffixStart .labeledTrailingLambda = false ∧
    pfIsSuffixStart .stop = false := by
  decide

end ParserProofs

section

namespace ParserProofs.IndexedCompoundOperation

open ParserProofs.BinaryOperators

inductive OperandKind where
  | other | string | nullableString | float | double
  | int | long | uint | ulong | byte | short | ubyte | ushort
  deriving DecidableEq

inductive Conversion where
  | identity | stringify | floatToDouble | intToFloat | intToDouble
  | longToFloat | longToDouble | toByte | toShort | toUByte | toUShort
  deriving DecidableEq

structure Plan where
  callee : UInt8
  elementConversion : Conversion := .identity
  valueConversion : Conversion := .identity
  resultConversion : Conversion := .identity
  deriving DecidableEq

private def OperandKind.unsigned : OperandKind → Bool
  | .uint | .ulong | .ubyte | .ushort => true
  | _ => false

private def floatingConversion : OperandKind → OperandKind → Conversion
  | .double, .float => .floatToDouble
  | .float, .int | .float, .byte | .float, .short => .intToFloat
  | .double, .int | .double, .byte | .double, .short => .intToDouble
  | .float, .long => .longToFloat
  | .double, .long => .longToDouble
  | _, _ => .identity

private def writeBackConversion : OperandKind → Conversion
  | .byte => .toByte
  | .short => .toShort
  | .ubyte => .toUByte
  | .ushort => .toUShort
  | _ => .identity

private def arithmeticCallee (op : BinaryOperator) (element : OperandKind) : UInt8 :=
  let operation := UInt8.ofNat (operatorCode op)
  match element with
  | .float => operation + 5
  | .double => operation + 10
  | _ =>
    match op with
    | .divide => if element.unsigned then 16 else operation
    | .modulo => if element.unsigned then 17 else operation
    | _ => operation

def plan (op : BinaryOperator) (element value result : OperandKind)
    (wrapResult : Bool) : Plan :=
  if op == .add && (element == .string || element == .nullableString) then
    { callee := 18
      elementConversion := if element == .string then .identity else .stringify
      valueConversion := if value == .string then .identity else .stringify }
  else
    { callee := arithmeticCallee op element
      valueConversion := floatingConversion element value
      resultConversion := if wrapResult then writeBackConversion result else .identity }

theorem nullable_string_converts_both_operands :
    plan .add .nullableString .nullableString .nullableString false =
      { callee := 18, elementConversion := .stringify, valueConversion := .stringify } := rfl

theorem float_widening_precedes_double_arithmetic :
    plan .multiply .double .float .double true =
      { callee := 13, valueConversion := .floatToDouble } := rfl

theorem unsigned_remainder_wraps_narrow_result :
    plan .modulo .ubyte .ubyte .ubyte true =
      { callee := 17, resultConversion := .toUByte } := rfl

theorem unsigned_division_uses_unsigned_callee (element value result : OperandKind)
    (wrapResult : Bool) (unsigned : element.unsigned = true) :
    (plan .divide element value result wrapResult).callee = 16 := by
  cases element <;> simp_all [OperandKind.unsigned, plan, arithmeticCallee]

end ParserProofs.IndexedCompoundOperation

end

section

/-!
KUU-4781: Lean port of the prefix-unary dispatcher.

Input token words use these bits:
- 0 `@`, 1 `!!`, 2 `!`, 3 `-`, 4 `+`, 5 `++`, 6 `--`
- 7 `is`, 8 `in` (used for the following-token lookahead)
- 9 integer literal text that is exactly the `Int32.min` operand

The result is one dispatch action. Operand parsing, numeric AST construction,
annotations, and increment/decrement desugaring remain in Swift.
-/
namespace ParserProofs

def puBit (word bit : Nat) : Bool :=
  (word / (2 ^ bit)) % 2 == 1

def puAt (w : Nat) : Bool := puBit w 0
def puBangBang (w : Nat) : Bool := puBit w 1
def puBang (w : Nat) : Bool := puBit w 2
def puMinus (w : Nat) : Bool := puBit w 3
def puPlus (w : Nat) : Bool := puBit w 4
def puPlusPlus (w : Nat) : Bool := puBit w 5
def puMinusMinus (w : Nat) : Bool := puBit w 6
def puIs (w : Nat) : Bool := puBit w 7
def puIn (w : Nat) : Bool := puBit w 8
def puIntMinOperand (w : Nat) : Bool := puBit w 9

def puActionPostfixOrPrimary : Nat := 0
def puActionAnnotated : Nat := 1
def puActionDoubleNot : Nat := 2
def puActionLogicalNot : Nat := 3
def puActionNegativeIntMin : Nat := 4
def puActionUnaryMinus : Nat := 5
def puActionUnaryPlus : Nat := 6
def puActionPrefixMutation : Nat := 7

/-- Priority-ordered prefix-unary dispatch. -/
def puDispatch (current next : Nat) : Nat :=
  if puAt current then puActionAnnotated
  else if puBangBang current then puActionDoubleNot
  else if puBang current then
    if puIs next || puIn next then puActionPostfixOrPrimary else puActionLogicalNot
  else if puMinus current then
    if puIntMinOperand next then puActionNegativeIntMin else puActionUnaryMinus
  else if puPlus current then puActionUnaryPlus
  else if puPlusPlus current || puMinusMinus current then puActionPrefixMutation
  else puActionPostfixOrPrimary

/-- Number of operator/literal tokens the selected prefix form owns before
    operand parsing. `prefixMutation` is speculative in Swift and may consume
    zero tokens when it falls back to postfix/primary parsing. -/
def puOwnedTokenCount (action : Nat) : Nat :=
  if action == puActionNegativeIntMin then 2
  else if action == puActionAnnotated || action == puActionDoubleNot ||
      action == puActionLogicalNot || action == puActionUnaryMinus ||
      action == puActionUnaryPlus then 1
  else 0

theorem pu_bangbang_priority :
    puDispatch 2 0 = puActionDoubleNot := by
  decide

theorem pu_bang_before_is_is_not_prefix (next : Nat) (h : puIs next) :
    puDispatch 4 next = puActionPostfixOrPrimary := by
  have hAt : puAt 4 = false := by decide
  have hBangBang : puBangBang 4 = false := by decide
  have hBang : puBang 4 = true := by decide
  simp [puDispatch, hAt, hBangBang, hBang, h]

theorem pu_minus_intmin_priority :
    puDispatch 8 (2 ^ 9) = puActionNegativeIntMin := by
  decide

theorem pu_owned_count_nonnegative (action : Nat) :
    0 ≤ puOwnedTokenCount action := by
  omega

end ParserProofs

end
