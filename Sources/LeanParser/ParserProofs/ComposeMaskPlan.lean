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

end ParserProofs
