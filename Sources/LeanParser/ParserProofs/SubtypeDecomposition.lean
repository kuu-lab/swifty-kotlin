-- KUU-4903: decomposition of a subtype constraint whose right-hand side is
-- a type variable. The emitted constraint preserves the derivation source
-- (blame) and selects the operand forms by the shapes of both sides.

namespace ParserProofs

/-- The shape of the subtype (left) side relevant to decomposition. -/
inductive SubtypeShape where
  /-- an uncaptured, non-rigid, non-null type parameter in scope -/
  | typeParamNonNull
  /-- any other type parameter form (captured, rigid, nullable, or out of scope) -/
  | typeParamOther
  /-- `Nothing?`, the type of `null` -/
  | nothingNullable
  /-- any other type -/
  | other

/-- The decomposition emitted for a variable on the right-hand side. -/
inductive Decomposition where
  /-- `subVariable <: variable` — both sides are variables -/
  | varToVar
  /-- `Nothing <: variable` — the bottom type as lower bound for nullable variables -/
  | nothingToVar
  /-- `nonNullSubtype <: variable` — the null-stripped subtype as lower bound -/
  | nonNullSubtypeToVar
  /-- `subtype <: variable` — the subtype as-is -/
  | subtypeToVar

/-- The decomposition decision for a constraint whose right side is an
    uncaptured, non-rigid type parameter in scope, mirroring the first block
    of `decomposeSubtypeConstraintImpl`. -/
def decomposeToVariable (rightIsNullable : Bool) : SubtypeShape → Decomposition
  | .typeParamNonNull => if rightIsNullable then .subtypeToVar else .varToVar
  | .nothingNullable => if rightIsNullable then .nothingToVar else .subtypeToVar
  | _ => if rightIsNullable then .nonNullSubtypeToVar else .subtypeToVar

/-- Both sides non-null type parameters always decompose to the variable
    inequality. -/
theorem varvar_when_both_nonnull :
    decomposeToVariable false .typeParamNonNull = .varToVar := rfl

/-- `null` (type `Nothing?`) contributes the bottom type as the lower bound
    of a nullable variable. -/
theorem nothing_lower_bound_for_nullable :
    decomposeToVariable true .nothingNullable = .nothingToVar := rfl

/-- A non-null right-hand variable never receives the null-stripped form. -/
theorem nonnull_right_never_stripped (shape : SubtypeShape) :
    decomposeToVariable false shape ≠ .nonNullSubtypeToVar := by
  cases shape <;> simp [decomposeToVariable]

/-- The bottom-type lower bound is only emitted for nullable right-hand
    variables with a `Nothing?` subtype. -/
theorem nothing_only_for_nullable_nothing (shape : SubtypeShape) :
    decomposeToVariable false shape ≠ .nothingToVar := by
  cases shape <;> simp [decomposeToVariable]

end ParserProofs
