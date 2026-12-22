/-! Classifier lookup and call-path syntax for qualified type references. -/

namespace ParserProofs.QualifiedClassReference

inductive Lookup where
  | scope | packagePath | classifierPath
  deriving DecidableEq, Repr

inductive Candidate where
  | ignored | package | classifier | value | blocker
  deriving DecidableEq, Repr

inductive Decision where
  | lookupPackagePath | appendPackage | bindClassifier (index : Nat) | useValue | reject
  deriving DecidableEq, Repr

def decide (lookup : Lookup) (candidates : List Candidate) (shadowed : Bool := false) : Decision :=
  if shadowed || candidates.any (· == .value) then .useValue
  else if candidates.any (· == .blocker) then .reject
  else
    match candidates.findIdx? (· == .classifier) with
    | some index => .bindClassifier index
    | none =>
      match lookup with
      | .scope =>
        if candidates.any (· == .package) then .appendPackage else .lookupPackagePath
      | .packagePath => .appendPackage
      | .classifierPath => .reject

theorem valueShadows (lookup : Lookup) (candidates : List Candidate)
    (hasValue : candidates.any (· == .value) = true) :
    decide lookup candidates = .useValue := by
  simp [decide, hasValue]

theorem classifierWins (lookup : Lookup) (candidates : List Candidate) (index : Nat)
    (noValue : candidates.any (· == .value) = false)
    (noBlocker : candidates.any (· == .blocker) = false)
    (firstClassifier : candidates.findIdx? (· == .classifier) = some index) :
    decide lookup candidates = .bindClassifier index := by
  simp [decide, noValue, noBlocker, firstClassifier]

theorem unresolvedAfterClassifierRejects (candidates : List Candidate)
    (noValue : candidates.any (· == .value) = false)
    (unresolved : candidates.findIdx? (· == .classifier) = none) :
    decide .classifierPath candidates = .reject := by
  simp [decide, noValue, unresolved]

theorem emptyScopeUsesPackagePath :
    decide .scope [] = .lookupPackagePath := rfl

theorem shadowedRootUsesValue (candidates : List Candidate) :
    decide .scope candidates true = .useValue := rfl

end ParserProofs.QualifiedClassReference

namespace ParserProofs.TypeQualifierCallPath

inductive Step where
  | name
  | member (hasTypeArguments hasValueArguments isExplicitCall : Bool)
  | call (hasTypeArguments hasValueArguments isTypeQualifier : Bool)
  deriving DecidableEq, Repr

structure Plan where
  segmentStarts : Array Nat
  isQualified : Bool
  deriving DecidableEq, Repr

private def walk (index : Nat) (result : Plan) (hasArguments : Bool) : List Step → Option Plan
  | [] => some result
  | .member hasTypeArguments false false :: rest =>
    walk (index + 1)
      ⟨result.segmentStarts.push index, result.isQualified || hasArguments⟩ hasTypeArguments rest
  | .call hasTypeArguments false true :: rest =>
    walk (index + 1) result (hasArguments || hasTypeArguments) rest
  | _ => none

def plan : List Step → Option Plan
  | .name :: rest => walk 1 ⟨#[0], false⟩ false rest
  | _ => none

@[simp] theorem nameOnly : plan [.name] = some ⟨#[0], false⟩ := rfl

@[simp] theorem explicitMemberRejected (hasTypeArguments hasValueArguments : Bool) (rest : List Step) :
    plan (.name :: .member hasTypeArguments hasValueArguments true :: rest) = none := by
  cases hasValueArguments <;> rfl

@[simp] theorem memberWithValueArgumentsRejected (hasTypeArguments isExplicitCall : Bool) (rest : List Step) :
    plan (.name :: .member hasTypeArguments true isExplicitCall :: rest) = none := rfl

@[simp] theorem ordinaryCallRejected (hasTypeArguments hasValueArguments : Bool) (rest : List Step) :
    plan (.name :: .call hasTypeArguments hasValueArguments false :: rest) = none := by
  cases hasValueArguments <;> rfl

@[simp] theorem qualifierCallWithValueArgumentsRejected (hasTypeArguments : Bool) (rest : List Step) :
    plan (.name :: .call hasTypeArguments true true :: rest) = none := rfl

theorem trailingQualifierCallKeepsNamedForm (hasTypeArguments : Bool) :
    plan [.name, .member false false false, .call hasTypeArguments false true] =
      some ⟨#[0, 1], false⟩ := rfl

theorem qualifierCallWithTypeArgumentsQualifiesNextSegment (hasTypeArguments : Bool) :
    plan [.name, .call true false true, .member hasTypeArguments false false] =
      some ⟨#[0, 2], true⟩ := rfl

end ParserProofs.TypeQualifierCallPath
