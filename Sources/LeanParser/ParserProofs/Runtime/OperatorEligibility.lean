namespace ParserProofs.Runtime.OperatorEligibility

inductive Convention where
  | indexedGet | indexedSet | getValue | setValue | provideDelegate
  | invoke | increment | decrement | binary | unary | equals
  deriving DecidableEq

inductive Violation where
  | needsMemberOrExtension | needsMember | noParams | singleParam
  | atLeastOne | atLeastTwo | atLeastThree | atMostTwo | atMostThree | exactlyTwo
  | defaultValue | vararg | invalidLast | suspendFunction | overridesAnyEquals
  deriving DecidableEq

structure Input where
  convention : Convention
  isMember : Bool
  isExtension : Bool
  isSuspend : Bool
  paramCount : UInt64
  firstDefault : UInt64
  firstVararg : UInt64
  lastHasDefault : Bool
  lastIsVararg : Bool

structure Result where
  violation : Option Violation

-- Absent flags use paramCount as the past-the-end index.
private def parameterIssue (i : Input) : Option Violation :=
  if i.firstDefault < i.paramCount && i.firstDefault <= i.firstVararg then some .defaultValue
  else if i.firstVararg < i.paramCount then some .vararg
  else none

private def delegateIssue (i : Input) (arityIssue : Option Violation) : Option Violation :=
  parameterIssue i <|> arityIssue <|> (if i.isSuspend then some .suspendFunction else none)

def check (i : Input) : Option Violation :=
  if i.convention != .equals && !(i.isMember || i.isExtension) then some .needsMemberOrExtension
  else match i.convention with
    | .equals =>
      if !i.isMember then some .needsMember
      else if i.paramCount != 1 then some .overridesAnyEquals
      else none
    | .indexedGet => if i.paramCount < 1 then some .atLeastOne else none
    | .indexedSet =>
      if i.paramCount < 2 then some .atLeastTwo
      else if i.lastHasDefault || i.lastIsVararg then some .invalidLast
      else none
    | .getValue => delegateIssue i (
        if i.paramCount < 2 then some .atLeastTwo
        else if i.paramCount > 2 then some .atMostTwo
        else none)
    | .setValue => delegateIssue i (
        if i.paramCount < 3 then some .atLeastThree
        else if i.paramCount > 3 then some .atMostThree
        else none)
    | .provideDelegate => delegateIssue i (if i.paramCount != 2 then some .exactlyTwo else none)
    | .binary => if i.paramCount != 1 then some .singleParam else parameterIssue i
    | .unary => if i.paramCount != 0 then some .noParams else none
    | .invoke | .increment | .decrement => none

theorem equalsRequiresMember (i : Input) (h : i.convention = .equals) (m : i.isMember = false) :
    check i = some .needsMember := by
  simp [check, h, m]

theorem setterNeedsTwoBeforeLastCheck (i : Input) (h : i.convention = .indexedSet)
    (m : i.isMember = true) (n : i.paramCount < 2) :
    check i = some .atLeastTwo := by
  simp [check, h, m, n]

-- @describe scalar
def run (input : Input) : Result := ⟨check input⟩

end ParserProofs.Runtime.OperatorEligibility
