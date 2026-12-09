import ParserProofs.Runtime.TokenInput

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
