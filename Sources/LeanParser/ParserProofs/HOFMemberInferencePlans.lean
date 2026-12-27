section

/- Original module: ComparatorMemberInference. -/

namespace ParserProofs.ComparatorMemberInference

inductive Member where
  | thenBy
  | thenByDescending
  | thenComparator
  | thenDescending
  | other
  deriving DecidableEq

inductive Plan where
  | skip
  | markOnly
  | selector
  | comparison
  | comparatorAndSelector
  deriving DecidableEq

def plan (member : Member) (argumentCount : Nat) (isLambdaOrCallableRef : Bool) : Plan :=
  match argumentCount, member, isLambdaOrCallableRef with
  | 1, .thenBy, true | 1, .thenByDescending, true => .selector
  | 1, .thenComparator, true | 1, .thenDescending, true => .comparison
  | 1, .other, true => .markOnly
  | 2, .thenBy, _ | 2, .thenByDescending, _ => .comparatorAndSelector
  | _, _, _ => .skip

theorem unsupported_arity (member : Member) (arity : Nat) (isLambdaOrCallableRef : Bool)
    (notOne : arity ≠ 1) (notTwo : arity ≠ 2) :
    plan member arity isLambdaOrCallableRef = .skip := by
  cases arity with
  | zero => cases member <;> cases isLambdaOrCallableRef <;> rfl
  | succ arity =>
      cases arity with
      | zero => exact (notOne rfl).elim
      | succ arity =>
          cases arity with
          | zero => exact (notTwo rfl).elim
          | succ arity => cases member <;> cases isLambdaOrCallableRef <;> rfl

theorem unary_plan_requires_lambda_or_callable_reference (member : Member) :
    plan member 1 false = .skip := by
  cases member <;> rfl

theorem two_arguments_select_only_key_comparator_overloads (member : Member)
    (isLambdaOrCallableRef : Bool) :
    plan member 2 isLambdaOrCallableRef = .comparatorAndSelector ↔
      member = .thenBy ∨ member = .thenByDescending := by
  cases member <;> simp [plan]

end ParserProofs.ComparatorMemberInference

end
