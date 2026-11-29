import ParserProofs.Runtime.TokenInput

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
  have notOuter : depth + 2 ≠ 1 := by omega
  simp [conditionOpener, opening, notOuter]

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
