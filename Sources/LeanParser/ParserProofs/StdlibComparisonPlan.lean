namespace ParserProofs.StdlibComparisonPlan

inductive Extremum where
  | minimum | maximum
  deriving DecidableEq

inductive Primitive where
  | integer | float | double
  deriving DecidableEq

inductive Predicate where
  | lessThan | greaterThan
  deriving DecidableEq

inductive Strategy where
  | primitive
  | floatingPoint (extremum : Extremum) (precision : Primitive)
  | comparable
  | comparator
  deriving DecidableEq

structure Plan where
  strategy : Strategy
  selectIf : Predicate
  foldFromRight : Bool
  deriving DecidableEq

structure Signature where
  firstPrimitive : Primitive
  allNumeric : Bool
  hasComparator : Bool
  hasComparableBound : Bool
  hasTypeParameters : Bool
  isVararg : Bool

private def primitivePlan (extremum : Extremum) (firstPrimitive : Primitive) : Plan :=
  let selectIf := match extremum with
    | .minimum => Predicate.lessThan
    | .maximum => Predicate.greaterThan
  let strategy := match firstPrimitive with
    | .integer => Strategy.primitive
    | .float | .double => Strategy.floatingPoint extremum firstPrimitive
  ⟨strategy, selectIf, false⟩

def fixedPlan (extremum : Extremum) (primitive : Primitive) (expectedArity arity : Nat) :
    Option Plan :=
  if arity = expectedArity then some (primitivePlan extremum primitive) else none

def signaturePlan (extremum : Extremum) (arity : Nat) (signature : Signature) : Option Plan :=
  if arity = 0 then none
  else if !signature.hasComparator && !signature.hasTypeParameters && signature.allNumeric then
    some (primitivePlan extremum signature.firstPrimitive)
  else
    let selectIf := match extremum with
      | .minimum => Predicate.greaterThan
      | .maximum => Predicate.lessThan
    let fixedMaximum := extremum == .maximum && !signature.isVararg
    if signature.hasComparableBound || (!signature.hasComparator && signature.hasTypeParameters) then
      some ⟨.comparable, selectIf, fixedMaximum && arity == 3⟩
    else if signature.hasComparator then
      some ⟨.comparator, selectIf, fixedMaximum && arity == 4⟩
    else none

theorem rejects_fixed_arity_mismatch (extremum : Extremum) (primitive : Primitive)
    {expectedArity arity : Nat} (mismatch : arity ≠ expectedArity) :
    fixedPlan extremum primitive expectedArity arity = none := by
  simp [fixedPlan, mismatch]

theorem floating_primitive_uses_runtime (extremum : Extremum) (arity : Nat) :
    (fixedPlan extremum .float arity arity).map Plan.strategy =
        some (.floatingPoint extremum .float) ∧
    (fixedPlan extremum .double arity arity).map Plan.strategy =
        some (.floatingPoint extremum .double) := by
  simp [fixedPlan, primitivePlan]

theorem missing_upper_bounds_keep_generic_comparison (extremum : Extremum)
    (arity : Nat) (primitive : Primitive) (allNumeric isVararg : Bool) :
    (signaturePlan extremum (arity + 1) ⟨primitive, allNumeric, false, false, true, isVararg⟩).map
      Plan.strategy = some .comparable := by
  simp [signaturePlan]

theorem comparator_without_comparable_bound (arity : Nat) (precision : Primitive)
    (allNumeric hasTypeParameters isVararg : Bool) :
    (signaturePlan .minimum (arity + 1) ⟨precision, allNumeric, true, false, hasTypeParameters, isVararg⟩).map
      Plan.selectIf = some .greaterThan ∧
    (signaturePlan .maximum (arity + 1) ⟨precision, allNumeric, true, false, hasTypeParameters, isVararg⟩).map
      Plan.selectIf = some .lessThan := by
  simp [signaturePlan]

theorem fixed_ternary_max_folds_from_right :
    signaturePlan .maximum 3 ⟨.integer, false, false, true, true, false⟩ =
      some ⟨.comparable, .lessThan, true⟩ ∧
    signaturePlan .maximum 4 ⟨.integer, false, true, false, true, false⟩ =
      some ⟨.comparator, .lessThan, true⟩ := by
  decide

theorem vararg_max_folds_from_left :
    signaturePlan .maximum 3 ⟨.integer, false, false, true, true, true⟩ =
      some ⟨.comparable, .lessThan, false⟩ ∧
    signaturePlan .maximum 4 ⟨.integer, false, true, false, true, true⟩ =
      some ⟨.comparator, .lessThan, false⟩ := by
  decide

end ParserProofs.StdlibComparisonPlan
