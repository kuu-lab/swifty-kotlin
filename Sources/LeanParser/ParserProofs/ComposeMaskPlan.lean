namespace ParserProofs

def composeMaskPlan (paramCount : Nat) (hasDefault : Bool) (maskCount : Nat) : Option (Nat × Nat) :=
  let defaults := if hasDefault then (paramCount + 30) / 31 else 0
  if maskCount > defaults then some (maskCount - defaults, defaults) else none

theorem compose_plan_sums_to_masks (paramCount : Nat) (hasDefault : Bool) (maskCount changes defaults : Nat)
    (h : composeMaskPlan paramCount hasDefault maskCount = some (changes, defaults)) :
    changes + defaults = maskCount := by
  unfold composeMaskPlan at h
  split at h <;> simp_all <;> omega

theorem compose_plan_defaults_shape (paramCount : Nat) (hasDefault : Bool) (maskCount changes defaults : Nat)
    (h : composeMaskPlan paramCount hasDefault maskCount = some (changes, defaults)) :
    defaults = (if hasDefault then (paramCount + 30) / 31 else 0) := by
  unfold composeMaskPlan at h
  split at h <;> simp_all

theorem compose_plan_changes_positive (paramCount : Nat) (hasDefault : Bool) (maskCount changes defaults : Nat)
    (h : composeMaskPlan paramCount hasDefault maskCount = some (changes, defaults)) :
    changes ≥ 1 := by
  unfold composeMaskPlan at h
  split at h <;> simp_all <;> omega

def composeMemberABI (sourceParamCount valueParamCount maskCount : Nat)
    (hasDefault isStatic isSuspend hasAnnotation hasComposer masksAreInt : Bool) : Bool :=
  !isStatic && !isSuspend && hasAnnotation && hasComposer && masksAreInt &&
    ((composeMaskPlan valueParamCount hasDefault maskCount).map Prod.fst ==
      some (max 1 ((sourceParamCount + 10) / 10)))

theorem compose_member_abi_iff (sourceParamCount valueParamCount maskCount : Nat)
    (hasDefault isStatic isSuspend hasAnnotation hasComposer masksAreInt : Bool) :
    composeMemberABI sourceParamCount valueParamCount maskCount
        hasDefault isStatic isSuspend hasAnnotation hasComposer masksAreInt = true ↔
      isStatic = false ∧ isSuspend = false ∧ hasAnnotation = true ∧ hasComposer = true ∧
      masksAreInt = true ∧
      maskCount = max 1 ((sourceParamCount + 10) / 10) +
        (if hasDefault then (valueParamCount + 30) / 31 else 0) := by
  have counts :
      ((composeMaskPlan valueParamCount hasDefault maskCount).map Prod.fst ==
        some (max 1 ((sourceParamCount + 10) / 10))) = true ↔
      maskCount = max 1 ((sourceParamCount + 10) / 10) +
        (if hasDefault then (valueParamCount + 30) / 31 else 0) := by
    simp only [beq_iff_eq]
    unfold composeMaskPlan
    split <;> simp_all <;> omega
  simp only [composeMemberABI, Bool.and_eq_true, counts, and_assoc]
  cases isStatic <;> cases isSuspend <;> simp

end ParserProofs
