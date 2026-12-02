-- KUU-4897: type-parameter substitution nullability adjustment. At a type
-- parameter node the substitution either does not apply (capture types and
-- variables absent from the substitution — which include same-named variables
-- owned by other scopes, since the map is keyed by identity — are preserved
-- verbatim), or applies with the nullability posture the parameter's own
-- nullability dictates.

namespace ParserProofs

/-- The nullability written at the parameter occurrence. -/
inductive ParamNullability where
  | nullable
  | platformType
  | nonNull
  deriving DecidableEq

/-- The substitution outcome at a parameter node. -/
inductive SubstOutcome where
  /-- The occurrence is preserved verbatim: no entry or a capture. -/
  | original
  /-- `T?` occurrence: the concrete type is wrapped nullable. -/
  | wrapNullable
  /-- Platform occurrence over an already-nullable concrete: used as is. -/
  | useConcretePlain
  /-- Platform occurrence over a non-null concrete: adjusted to platform. -/
  | adjustToPlatform
  /-- Non-null occurrence: the concrete type is used verbatim. -/
  | useConcreteNonNull
  deriving DecidableEq

/-- The decision table, parameterized by whether the occurrence belongs to a
    capture, whether the substitution has an entry for this variable, the
    occurrence's nullability, and the concrete replacement's nullability. -/
def substituteDecision (hasCapture hasEntry : Bool)
    (nullability : ParamNullability) (concreteNullable : Bool) : SubstOutcome :=
  if hasCapture || !hasEntry then
    .original
  else
    match nullability with
    | .nullable => .wrapNullable
    | .platformType => if concreteNullable then .useConcretePlain else .adjustToPlatform
    | .nonNull => .useConcreteNonNull

/-- Occurrences outside the substitution — free variables of any owner — are
    preserved verbatim. -/
theorem free_variables_preserved (nullability : ParamNullability) (concreteNullable : Bool) :
    substituteDecision false false nullability concreteNullable = .original := by
  simp [substituteDecision]

/-- Capture occurrences are preserved verbatim even when the substitution
    nominally has an entry. -/
theorem captures_preserved (nullability : ParamNullability) (concreteNullable : Bool) :
    substituteDecision true true nullability concreteNullable = .original ∧
    substituteDecision true false nullability concreteNullable = .original := by
  constructor <;> simp [substituteDecision]

/-- An applicable substitution never preserves the original occurrence. -/
theorem applicable_never_original (nullability : ParamNullability) (concreteNullable : Bool) :
    substituteDecision false true nullability concreteNullable ≠ .original := by
  cases nullability <;> cases concreteNullable <;> simp [substituteDecision]

/-- Nullable occurrences always wrap, regardless of the concrete type. -/
theorem nullable_always_wraps (concreteNullable : Bool) :
    substituteDecision false true .nullable concreteNullable = .wrapNullable := by
  cases concreteNullable <;> rfl

/-- Platform occurrences never wrap unconditionally: the concrete is reused
    when already nullable and adjusted otherwise. -/
theorem platform_adjustment_table (concreteNullable : Bool) :
    substituteDecision false true .platformType concreteNullable =
      (if concreteNullable then .useConcretePlain else .adjustToPlatform) := by
  cases concreteNullable <;> rfl

end ParserProofs
