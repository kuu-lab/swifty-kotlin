import ParserProofs.Runtime.FrontendExpressionsClosuresRuntime
import ParserProofs.Runtime.TypeArgumentScans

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
