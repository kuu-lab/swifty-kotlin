-- KUU-4900: function-type subtyping. Arguments compare contravariantly and
-- the result covariantly; parameter lists that cannot be aligned are
-- rejected before any oracle query matters.

namespace ParserProofs

/-- Function-subtype acceptance mirroring the `.functionType`/`.functionType`
    case of `isSubtype`: a callable-reference target cannot accept a plain
    function source, the flattened parameter counts and suspend attributes
    must agree, nullability must be compatible, every parameter must be a
    supertype of the target's parameter (contravariant), and the source return
    type must be a subtype of the target's (covariant). -/
def functionSubtypeAccepted
    (callableReferenceMismatch countsEqual suspendEqual nullabilityOk : Bool)
    (paramContravariant : List Bool) (returnCovariant : Bool) : Bool :=
  !callableReferenceMismatch && countsEqual && suspendEqual && nullabilityOk &&
    paramContravariant.all id && returnCovariant

/-- A callable-reference mismatch is always rejected regardless of the rest. -/
theorem callable_mismatch_rejected (countsEqual suspendEqual nullabilityOk : Bool)
    (params : List Bool) (ret : Bool) :
    functionSubtypeAccepted true countsEqual suspendEqual nullabilityOk params ret = false := rfl

/-- Misaligned parameter counts are rejected regardless of oracle results. -/
theorem count_mismatch_rejected (suspendEqual nullabilityOk : Bool)
    (params : List Bool) (ret : Bool) :
    functionSubtypeAccepted false false suspendEqual nullabilityOk params ret = false := rfl

/-- Acceptance requires every parameter's contravariant check to hold. -/
theorem acceptance_requires_all_params (nullabilityOk : Bool) (params : List Bool) (ret : Bool)
    (h : functionSubtypeAccepted false true true nullabilityOk params ret = true) :
    params.all id = true := by
  simp only [functionSubtypeAccepted, Bool.and_eq_true] at h
  exact h.1.2

/-- Acceptance requires the covariant return check. -/
theorem acceptance_requires_return (nullabilityOk : Bool) (params : List Bool) (ret : Bool)
    (h : functionSubtypeAccepted false true true nullabilityOk params ret = true) :
    ret = true := by
  simp only [functionSubtypeAccepted, Bool.and_eq_true] at h
  exact h.2

/-- With all structural checks passing, acceptance is exactly the conjunction
    of the oracle directions: reversing any single parameter's comparison
    flips the verdict. -/
theorem single_param_flip_changes_verdict (ret : Bool) :
    functionSubtypeAccepted false true true true [true] ret = ret ∧
    functionSubtypeAccepted false true true true [false] ret = false := ⟨rfl, by cases ret <;> rfl⟩

end ParserProofs
