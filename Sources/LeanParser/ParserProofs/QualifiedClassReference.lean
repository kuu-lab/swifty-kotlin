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
