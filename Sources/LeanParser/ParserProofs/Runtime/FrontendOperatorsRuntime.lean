import ParserProofs.FrontendOperators
import ParserProofs.Runtime.TokenInput
import ParserProofs.Runtime.TypeArgumentScans


set_option warningAsError true

namespace TypeArguments.FFI

inductive BalancedDelimiterResult where
  | missingOpen (index : Nat)
  | matched (index : Nat)
  | exhausted (index : Nat)
  deriving DecidableEq

def balancedDelimiterTail (input : Input) (opening closing : Kind) (index depth : Nat) :
    Nat → BalancedDelimiterResult
  | 0 => .exhausted index
  | fuel + 1 =>
    let kind := (input.get index).kind
    if kind == opening then balancedDelimiterTail input opening closing (index + 1) (depth + 1) fuel
    else if kind == closing then
      if depth == 1 then .matched index
      else balancedDelimiterTail input opening closing (index + 1) (depth - 1) fuel
    else balancedDelimiterTail input opening closing (index + 1) depth fuel

def scanBalancedDelimiter (input : Input) (start : Nat) (opening closing : Kind) :
    BalancedDelimiterResult :=
  if (input.get start).kind != opening then .missingOpen start
  else balancedDelimiterTail input opening closing start 0 (input.count - start)

theorem balancedDelimiterRejectsMissingOpen
    (missing : (input.get start).kind ≠ opening) :
    scanBalancedDelimiter input start opening closing = .missingOpen start := by
  simp [scanBalancedDelimiter, missing]

theorem balancedDelimiterAdvancesOpening
    (openToken : (input.get index).kind = opening) :
    balancedDelimiterTail input opening closing index depth (fuel + 1) =
      balancedDelimiterTail input opening closing (index + 1) (depth + 1) fuel := by
  simp [balancedDelimiterTail, openToken]

theorem balancedDelimiterAdvancesNestedClose
    (closeToken : (input.get index).kind = closing)
    (notOpening : (input.get index).kind ≠ opening)
    (nested : 1 < depth) :
    balancedDelimiterTail input opening closing index depth (fuel + 1) =
      balancedDelimiterTail input opening closing (index + 1) (depth - 1) fuel := by
  have different : closing ≠ opening := by
    intro same
    apply notOpening
    rw [closeToken, same]
  simp [balancedDelimiterTail, closeToken, different, Nat.ne_of_gt nested]

theorem balancedDelimiterStopsAtOuterClose
    (closeToken : (input.get index).kind = closing)
    (notOpening : (input.get index).kind ≠ opening) :
    balancedDelimiterTail input opening closing index 1 (fuel + 1) = .matched index := by
  have different : closing ≠ opening := by
    intro same
    apply notOpening
    rw [closeToken, same]
  simp [balancedDelimiterTail, closeToken, different]

theorem balancedDelimiterAdvancesOther
    (notOpening : (input.get index).kind ≠ opening)
    (notClosing : (input.get index).kind ≠ closing) :
    balancedDelimiterTail input opening closing index depth (fuel + 1) =
      balancedDelimiterTail input opening closing (index + 1) depth fuel := by
  simp [balancedDelimiterTail, notOpening, notClosing]

theorem balancedDelimiterStopsAtFuelBoundary :
    balancedDelimiterTail input opening closing index depth 0 = .exhausted index := rfl

theorem balancedDelimiterConsumesThroughClose
    (openToken : (input.get start).kind = opening)
    (closeToken : (input.get (start + 1)).kind = closing)
    (notOpening : (input.get (start + 1)).kind ≠ opening)
    (enough : 2 ≤ input.count - start) :
    scanBalancedDelimiter input start opening closing = .matched (start + 1) := by
  have different : closing ≠ opening := by
    intro same
    apply notOpening
    rw [closeToken, same]
  cases countEq : input.count - start with
  | zero => omega
  | succ remaining =>
    cases remaining with
    | zero => omega
    | succ rest =>
      simp [scanBalancedDelimiter, openToken, balancedDelimiterTail, closeToken, different, countEq]

-- @describe borrowedTokenScan TypeArguments.FFI.scanBalancedDelimiterFrom
@[export kswiftk_lean_balanced_delimiter]
def scanBalancedDelimiterFrom (context count start : USize) (opening closing : UInt8) : IO UInt64 := do
  let input := callbackInput context count
  let result := scanBalancedDelimiter input start.toNat (decodeKind opening) (decodeKind closing)
  let encoded := match result with
    | .missingOpen _ => 0
    | .matched index => index * 4 + 1
    | .exhausted index => index * 4 + 2
  return encoded.toUInt64

end TypeArguments.FFI

/-
Record-shaped binary operator resolution for the generated scalar binding.
-/

namespace ParserProofs.Runtime.BinaryOperator

open ParserProofs.BinaryOperators

structure Input where
  token : UInt8
  identifier : UInt8

structure Result where
  operatorCode : UInt8

-- @describe scalar ParserProofs.Runtime.BinaryOperator.run
def run (input : Input) : Result :=
  match binaryOperator (inputFromCode input.token.toNat) (identifierFromCode input.identifier.toNat) with
  | some op => ⟨UInt8.ofNat (operatorCode op)⟩
  | none => ⟨255⟩

end ParserProofs.Runtime.BinaryOperator

/-
Record-shaped binary operator precedence for the generated scalar binding.
-/

namespace ParserProofs.Runtime.BinaryPrecedence

open ParserProofs.BinaryOperators

structure Input where
  op : UInt8

structure Result where
  precedence : UInt8

-- @describe scalar ParserProofs.Runtime.BinaryPrecedence.run
def run (input : Input) : Result :=
  ⟨match input.op.toNat with
  | 1 => UInt8.ofNat (precedence .add) | 2 => UInt8.ofNat (precedence .subtract)
  | 3 => UInt8.ofNat (precedence .multiply) | 4 => UInt8.ofNat (precedence .divide)
  | 5 => UInt8.ofNat (precedence .modulo) | 6 => UInt8.ofNat (precedence .equal)
  | 7 => UInt8.ofNat (precedence .notEqual) | 8 => UInt8.ofNat (precedence .identityEqual)
  | 9 => UInt8.ofNat (precedence .notIdentityEqual) | 10 => UInt8.ofNat (precedence .lessThan)
  | 11 => UInt8.ofNat (precedence .lessOrEqual) | 12 => UInt8.ofNat (precedence .greaterThan)
  | 13 => UInt8.ofNat (precedence .greaterOrEqual) | 14 => UInt8.ofNat (precedence .logicalAnd)
  | 15 => UInt8.ofNat (precedence .logicalOr) | 16 => UInt8.ofNat (precedence .elvis)
  | 17 => UInt8.ofNat (precedence .rangeTo) | 18 => UInt8.ofNat (precedence .rangeUntil)
  | 19 => UInt8.ofNat (precedence .downTo) | 20 => UInt8.ofNat (precedence .step)
  | 21 => UInt8.ofNat (precedence .bitwiseAnd) | 22 => UInt8.ofNat (precedence .bitwiseOr)
  | 23 => UInt8.ofNat (precedence .bitwiseXor) | 24 => UInt8.ofNat (precedence .shl)
  | 25 => UInt8.ofNat (precedence .shr) | 26 => UInt8.ofNat (precedence .ushr)
  | _ => 255⟩

end ParserProofs.Runtime.BinaryPrecedence

/-
Record-shaped binary operator right-associativity for the generated scalar binding.
-/

namespace ParserProofs.Runtime.BinaryRightAssociative

structure Input where
  op : UInt8

structure Result where
  rightAssociative : Bool

-- @describe scalar ParserProofs.Runtime.BinaryRightAssociative.run
def run (input : Input) : Result :=
  ⟨input.op.toNat == 16⟩

end ParserProofs.Runtime.BinaryRightAssociative


set_option warningAsError true

namespace TypeArguments.FFI

inductive BraceBodyBoundary where
  | closed (index : Nat)
  | exhausted (index : Nat)
  deriving DecidableEq

def braceBodyBoundary (input : Input) (stopAtEOF : Bool) (index depth : Nat) : Nat → BraceBodyBoundary
  | 0 => .exhausted index
  | fuel + 1 =>
    match (input.get index).kind with
    | .eof =>
      if stopAtEOF then .exhausted index else braceBodyBoundary input stopAtEOF (index + 1) depth fuel
    | .openBrace => braceBodyBoundary input stopAtEOF (index + 1) (depth + 1) fuel
    | .closeBrace =>
      if depth == 1 then .closed index
      else braceBodyBoundary input stopAtEOF (index + 1) (depth - 1) fuel
    | _ => braceBodyBoundary input stopAtEOF (index + 1) depth fuel

structure BraceBodyPlan where
  bodyEnd : Nat
  cursor : Nat
  balanced : Bool
  deriving DecidableEq

def planBraceBody (input : Input) (opening : Nat) (rewindIfUnclosed : Bool) : BraceBodyPlan :=
  let start := opening + 1
  match braceBodyBoundary input rewindIfUnclosed start 1 (input.count - start) with
  | .closed close => ⟨close, close + 1, true⟩
  | .exhausted stop => ⟨stop, if rewindIfUnclosed then opening else stop, false⟩

theorem braceBodyOpensNestedBrace (opening : (input.get index).kind = .openBrace) :
    braceBodyBoundary input mode index depth (fuel + 1) =
      braceBodyBoundary input mode (index + 1) (depth + 1) fuel := by
  simp [braceBodyBoundary, opening]

theorem braceBodyPassesInnerClose
    (closing : (input.get index).kind = .closeBrace) (nested : 1 < depth) :
    braceBodyBoundary input mode index depth (fuel + 1) =
      braceBodyBoundary input mode (index + 1) (depth - 1) fuel := by
  simp [braceBodyBoundary, closing, Nat.ne_of_gt nested]

theorem braceBodyStopsAtOuterClose (closing : (input.get index).kind = .closeBrace) :
    braceBodyBoundary input mode index 1 (fuel + 1) = .closed index := by
  simp [braceBodyBoundary, closing]

theorem lambdaBraceBodyLeavesEOF (eof : (input.get index).kind = .eof) :
    braceBodyBoundary input true index depth (fuel + 1) = .exhausted index := by
  simp [braceBodyBoundary, eof]

theorem lambdaBraceBodyRewindsWhenUnclosed
    (unclosed : braceBodyBoundary input true (opening + 1) 1 (input.count - (opening + 1)) =
      .exhausted stop) :
    planBraceBody input opening true = ⟨stop, opening, false⟩ := by
  simp [planBraceBody, unclosed]

theorem braceBodyPlanConsumesThroughClose
    (closed : braceBodyBoundary input mode (opening + 1) 1 (input.count - (opening + 1)) =
      .closed close) :
    planBraceBody input opening mode = ⟨close, close + 1, true⟩ := by
  simp [planBraceBody, closed]

/-- Scan a brace body starting at the opening brace `start`. Result + 1 encodes
`bodyEnd * 4 + action` where action 1 = balanced close, 2 = rewound to the
opening because the body never closed, 0 = exhausted without rewind. -/
-- @describe borrowedTokenScan TypeArguments.FFI.braceBodyFFI
@[export kswiftk_lean_brace_body]
def braceBodyFFI (context count start rewind : USize) : IO UInt64 :=
  let input := callbackInput context count
  let plan := planBraceBody input start.toNat (rewind != 0)
  pure ((plan.bodyEnd * 4 +
    (if plan.balanced then 1 else if plan.cursor == start.toNat then 2 else 0)).toUInt64 + 1)

end TypeArguments.FFI


namespace ParserProofs.Runtime.CompoundAssignmentFFI

open ParserProofs.CompoundAssignment
open TypeArguments.FFI

private def encodeOperator : Operator → UInt64
  | .plus => 1
  | .minus => 2
  | .times => 3
  | .div => 4
  | .mod => 5

-- @describe borrowedTokenScan ParserProofs.Runtime.CompoundAssignmentFFI.scanFFI
@[export kswiftk_lean_compound_assignment_scan]
def scanFFI (context count : USize) : IO UInt64 :=
  let input := callbackInput context count
  pure <| match scan input 0 {} input.count with
  | none => 0
  | some (index, op) => index.toUInt64 * 8 + encodeOperator op

private def decodeLHS : UInt8 → LHS
  | 0 => .name
  | 1 => .indexed
  | 2 => .member
  | 3 => .safeMember
  | 4 => .call
  | 5 => .thisRef
  | 6 => .nullAssert
  | _ => .other

private def encodePlan : Plan → UInt8
  | .reject => 0
  | .name => 1
  | .indexed => 2
  | .member => 3
  | .safeMember => 4
  | .callResult => 5
  | .nullAssertedIndexed => 6

def planFFI (lhs allowMemberAssign explicitCall hasTypeArguments hasArguments
    hasIndexedOperand : UInt8) : UInt8 :=
  encodePlan <| plan (decodeLHS lhs) (allowMemberAssign != 0) (explicitCall != 0)
    (hasTypeArguments != 0) (hasArguments != 0) (hasIndexedOperand != 0)

structure Input where
  lhs : UInt8
  allowMemberAssign : UInt8
  explicitCall : UInt8
  hasTypeArguments : UInt8
  hasArguments : UInt8
  hasIndexedOperand : UInt8

structure Result where
  plan : UInt8

-- Preserve the original byte-domain policy: all nonzero flag bytes
-- mean true and any unrecognized LHS code maps to .other.
-- @describe scalar ParserProofs.Runtime.CompoundAssignmentFFI.run
def run (input : Input) : Result :=
  ⟨planFFI input.lhs input.allowMemberAssign input.explicitCall
    input.hasTypeArguments input.hasArguments input.hasIndexedOperand⟩

end ParserProofs.Runtime.CompoundAssignmentFFI


-- Original module: ParserProofs.Runtime.ControlFlowConditions

set_option warningAsError true

namespace TypeArguments.FFI

def conditionOpener (input : Input) (index depth : Nat) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    match (input.get index).kind with
    | .nonToken | .eof => none
    | .closeParen => conditionOpener input (index + 1) (depth + 1) fuel
    | .openParen =>
      if depth == 1 then
        if fuel == 0 then none else some (index + 1)
      else conditionOpener input (index + 1) (depth - 1) fuel
    | _ => conditionOpener input (index + 1) depth fuel

def trailingConditionOpener (input : Input) (limit : Nat) : Option Nat :=
  if (input.get 0).kind == .closeParen then conditionOpener input 1 1 (limit - 1)
  else none

def hasDirectDo (input : Input) (index : Nat) : Nat → Bool
  | 0 => false
  | fuel + 1 => (input.get index).kind == .doKeyword || hasDirectDo input (index + 1) fuel

def hasTopLevelDo (input : Input) (index : Nat) (depth : GroupDepth) : Nat → Bool
  | 0 => false
  | fuel + 1 =>
    let kind := (input.get index).kind
    if depth.paren == 0 && depth.bracket == 0 && depth.brace == 0 && kind == .doKeyword then true
    else hasTopLevelDo input (index - 1) (depth.step kind) fuel

def endsWithControlFlowCondition (input : Input) (syntaxChildren : Bool) : Bool :=
  let limit := if syntaxChildren then min 64 input.count else input.count
  match trailingConditionOpener input limit with
  | none => false
  | some opener =>
    match (input.get opener).kind with
    | .ifKeyword | .whenKeyword | .forKeyword | .catchKeyword => true
    | .whileKeyword =>
      if syntaxChildren then !(hasDirectDo input 0 input.count)
      else !(hasTopLevelDo input (input.count - 1) {} (input.count - (opener + 1)))
    | _ => false

theorem conditionOpenerStopsAtSyntaxNode (node : (input.get index).kind = .nonToken) :
    conditionOpener input index depth fuel = none := by
  cases fuel <;> simp [conditionOpener, node]

theorem conditionOpenerFindsOuterOpeningParen (opening : (input.get index).kind = .openParen) :
    conditionOpener input index 1 (fuel + 2) = some (index + 1) := by
  simp [conditionOpener, opening]

theorem conditionOpenerSkipsInnerOpeningParen (opening : (input.get index).kind = .openParen) :
    conditionOpener input index (depth + 2) (fuel + 1) =
      conditionOpener input (index + 1) (depth + 1) fuel := by
  simp [conditionOpener, opening]

theorem hasDirectDoFindsToken (input : Input) (index fuel offset : Nat)
    (within : offset < fuel) (token : (input.get (index + offset)).kind = .doKeyword) :
    hasDirectDo input index fuel = true := by
  induction fuel generalizing index offset with
  | zero => omega
  | succ fuel ih =>
    cases offset with
    | zero =>
      have atIndex : (input.get index).kind = .doKeyword := by simpa using token
      simp [hasDirectDo, atIndex]
    | succ offset =>
      have found := ih (index + 1) offset (by omega) (by simpa [Nat.add_assoc, Nat.add_comm 1] using token)
      simp [hasDirectDo, found]

theorem syntaxWhileContinuesIffNoDirectDo
    (opener : trailingConditionOpener input (min 64 input.count) = some index)
    (keyword : (input.get index).kind = .whileKeyword) :
    endsWithControlFlowCondition input true = true ↔ hasDirectDo input 0 input.count = false := by
  simp [endsWithControlFlowCondition, opener, keyword]

theorem syntaxDoWhileDoesNotContinue
    (opener : trailingConditionOpener input (min 64 input.count) = some index)
    (keyword : (input.get index).kind = .whileKeyword)
    (within : offset < input.count) (doToken : (input.get offset).kind = .doKeyword) :
    endsWithControlFlowCondition input true = false := by
  have found := hasDirectDoFindsToken input 0 input.count offset within (by simpa using doToken)
  simp [endsWithControlFlowCondition, opener, keyword, found]

theorem flatWhileContinuesIffNoTopLevelDo
    (opener : trailingConditionOpener input input.count = some index)
    (keyword : (input.get index).kind = .whileKeyword) :
    endsWithControlFlowCondition input false = true ↔
      hasTopLevelDo input (input.count - 1) {} (input.count - (index + 1)) = false := by
  simp [endsWithControlFlowCondition, opener, keyword]

theorem hasTopLevelDoAtStart (token : (input.get index).kind = .doKeyword) :
    hasTopLevelDo input index {} (fuel + 1) = true := by
  simp [hasTopLevelDo, token]

end TypeArguments.FFI


set_option warningAsError true

namespace TypeArguments.FFI

structure PendingInfixScan where
  accepted : Bool
  stop : Nat
  deriving DecidableEq, Repr

def pendingInfixOperator : Kind → Bool
  | .plus | .minus | .star | .slash | .percent | .equalEqual | .bangEqual
  | .tripleEqual | .notTripleEqual | .lessOrEqual | .greaterOrEqual
  | .ampAmp | .barBar | .questionColon | .dotDot | .dotDotLt | .dot
  | .questionDot | .doubleColon | .isKeyword | .varianceIn => true
  | _ => false

theorem pendingInfixOperatorIff :
    pendingInfixOperator kind = true ↔ kind ∈
      [.plus, .minus, .star, .slash, .percent, .equalEqual, .bangEqual,
       .tripleEqual, .notTripleEqual, .lessOrEqual, .greaterOrEqual,
       .ampAmp, .barBar, .questionColon, .dotDot, .dotDotLt, .dot,
       .questionDot, .doubleColon, .isKeyword, .varianceIn] := by
  cases kind <;> simp [pendingInfixOperator]

def pendingInfixParity (runLength : Nat) : Bool :=
  runLength ≥ 2 && runLength % 2 == 0

def matchingOpenFrom (input : Input) (index depth : Nat) (opening closing : Kind) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if index ≥ input.count then none
    else
      let kind := (input.get index).kind
      if kind == .nonToken then none
      else if kind == closing then matchingOpenFrom input (index + 1) (depth + 1) opening closing fuel
      else if kind == opening then
        if depth == 1 then some index
        else matchingOpenFrom input (index + 1) (depth - 1) opening closing fuel
      else matchingOpenFrom input (index + 1) depth opening closing fuel
termination_by fuel => fuel

def matchingOpen (input : Input) (closingIndex : Nat) (opening closing : Kind) : Option Nat :=
  if closingIndex < input.count then
    matchingOpenFrom input (closingIndex + 1) 1 opening closing (input.count - closingIndex - 1)
  else none

theorem matchingOpenFromStopsAtOpening
    (within : index < input.count)
    (opening : (input.get index).kind = openingKind)
    (different : openingKind ≠ closingKind)
    (notNode : openingKind ≠ .nonToken) (fuel : Nat) :
    matchingOpenFrom input index 1 openingKind closingKind (fuel + 1) = some index := by
  simp [matchingOpenFrom, within, opening, different, notNode]

theorem matchingOpenStopsAtAdjacentOpening
    (opening : (input.get (index + 1)).kind = openingKind)
    (different : openingKind ≠ closingKind)
    (notNode : openingKind ≠ .nonToken)
    (within : index + 1 < input.count) :
    matchingOpen input index openingKind closingKind = some (index + 1) := by
  unfold matchingOpen
  have closingWithin : index < input.count := by omega
  simp only [ite_eq_left closingWithin]
  have fuelPositive : 0 < input.count - index - 1 := by omega
  cases fuelEq : input.count - index - 1 with
  | zero => omega
  | succ fuel =>
    exact matchingOpenFromStopsAtOpening (by omega) opening different notNode fuel

def isPendingRunOperand : Kind → Bool
  | .identifier | .backtickedIdentifier | .literal | .thisKeyword | .superKeyword
  | .booleanLiteral | .nullLiteral => true
  | _ => false

def isPendingOperandEnd (input : Input) (index : Nat) : Nat → Bool
  | 0 => false
  | fuel + 1 =>
    if index ≥ input.count then false
    else
      match (input.get index).kind with
      | .identifier | .backtickedIdentifier =>
        if index + 1 ≥ input.count then true else !(isPendingOperandEnd input (index + 1) fuel)
      | .literal | .stringStart | .templateEnd | .thisKeyword | .superKeyword
      | .booleanLiteral | .nullLiteral | .closeParen | .closeBracket | .closeBrace | .bangBang => true
      | _ => false
termination_by fuel => fuel

def postfixOperandStart (input : Input) (index : Nat) (includeMembers : Bool) : Nat → Nat
  | 0 => index
  | fuel + 1 =>
    if index ≥ input.count then index
    else
      match (input.get index).kind with
      | .bangBang =>
        if index + 1 < input.count then postfixOperandStart input (index + 1) includeMembers fuel else index
      | .closeParen | .closeBracket =>
        let opening := if (input.get index).kind == .closeParen then .openParen else .openBracket
        match matchingOpen input index opening (input.get index).kind with
        | none => index
        | some openIndex =>
          let start :=
            if openIndex + 1 < input.count && isPendingOperandEnd input (openIndex + 1) input.count then
              postfixOperandStart input (openIndex + 1) true fuel
            else openIndex
          postfixOperandStart input start true fuel
      | _ =>
        if includeMembers && index + 1 < input.count &&
            ((input.get (index + 1)).kind == .dot || (input.get (index + 1)).kind == .questionDot) &&
            index + 2 < input.count then
          postfixOperandStart input (index + 2) true fuel
        else index
termination_by fuel => fuel
decreasing_by all_goals omega

def boundedPostfixStart (input : Input) (index : Nat) (fuel : Nat) : Nat :=
  min input.count (max index (postfixOperandStart input index true fuel))

def nextAfterPostfix (input : Input) (index : Nat) (fuel : Nat) : Nat :=
  min input.count (boundedPostfixStart input index fuel + 1)

theorem nextAfterPostfixMakesProgress (beforeEnd : index < input.count) :
    index < nextAfterPostfix input index fuel := by
  simp [nextAfterPostfix, boundedPostfixStart]
  omega

def reverseSuffix (input : Input) (index : Nat) : Input :=
  ⟨input.count - index, fun offset => input.get (index + offset)⟩

def scanPendingInfixRun (input : Input) (index runLength : Nat) : Nat → PendingInfixScan
  | 0 => ⟨pendingInfixParity runLength, min index input.count⟩
  | fuel + 1 =>
    if index ≥ input.count then ⟨pendingInfixParity runLength, input.count⟩
    else
      let token := input.get index
      if token.identifierLike && index + 1 < input.count && (input.get (index + 1)).kind == .at then
        if index + 2 < input.count &&
            ((input.get (index + 2)).kind == .thisKeyword || (input.get (index + 2)).kind == .superKeyword) then
          scanPendingInfixRun input (index + 3) (runLength + 1) fuel
        else ⟨pendingInfixParity runLength, index⟩
      else if isPendingRunOperand token.kind then
        scanPendingInfixRun input (nextAfterPostfix input index input.count) (runLength + 1) fuel
      else if token.kind == .bangBang then
        scanPendingInfixRun input (index + 1) runLength fuel
      else if token.kind == .closeParen || token.kind == .closeBracket then
        let opening := if token.kind == .closeParen then .openParen else .openBracket
        match matchingOpen input index opening token.kind with
        | none => ⟨false, index⟩
        | some _ =>
          if token.kind == .closeParen && endsWithControlFlowCondition (reverseSuffix input index) false then
            ⟨pendingInfixParity runLength, index⟩
          else
            scanPendingInfixRun input (nextAfterPostfix input index input.count) (runLength + 1) fuel
      else ⟨pendingInfixParity runLength, index⟩
termination_by fuel => fuel

def scanPendingInfixOperator (input : Input) : PendingInfixScan :=
  if input.count == 0 then ⟨false, 0⟩
  else if pendingInfixOperator (input.get 0).kind then ⟨true, 0⟩
  else if (input.get 0).kind != .identifier then ⟨false, 0⟩
  else if input.count > 1 &&
      ((input.get 1).kind == .dot || (input.get 1).kind == .questionDot || (input.get 1).kind == .doubleColon) then
    ⟨false, 1⟩
  else scanPendingInfixRun input 0 0 input.count

theorem pendingInfixRunStopsAtFirstOther
    (other : isPendingRunOperand (input.get index).kind = false)
    (notBangBang : (input.get index).kind ≠ .bangBang)
    (notClosing : (input.get index).kind ≠ .closeParen ∧ (input.get index).kind ≠ .closeBracket)
    (noLabel : ¬((input.get index).identifierLike && index + 1 < input.count &&
      (input.get (index + 1)).kind = .at))
    (inRange : index < input.count) :
    scanPendingInfixRun input index runLength (fuel + 1) =
      ⟨pendingInfixParity runLength, index⟩ := by
  unfold scanPendingInfixRun
  have notFinished : ¬ index ≥ input.count := by omega
  simp only [notFinished, ite_false]
  by_cases label : (input.get index).identifierLike && index + 1 < input.count &&
      (input.get (index + 1)).kind == .at
  · exact (noLabel label).elim
  · simp [label, other, notBangBang, notClosing]

end TypeArguments.FFI

/-
Record-shaped postfix dispatch for the generated word binding.
-/

namespace ParserProofs.Runtime.PostfixDispatch

open ParserProofs

structure Input where
  current : UInt64
  next : UInt64
  third : UInt64

structure Result where
  action : UInt64
  suffixStart : UInt64

-- @describe word ParserProofs.Runtime.PostfixDispatch.run
def run (input : Input) : Result :=
  let action := pfDispatchWords input.current.toNat input.next.toNat input.third.toNat
  ⟨UInt64.ofNat (pfEncodeAction action), if pfIsSuffixStart action then 1 else 0⟩

end ParserProofs.Runtime.PostfixDispatch
