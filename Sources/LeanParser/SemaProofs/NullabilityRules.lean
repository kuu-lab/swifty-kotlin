-- KUU-4895: the nullability subtyping lattice. Non-null may widen to
-- nullable, platform types are flexible in both directions, and the reverse
-- narrowing from nullable to non-null is the single rejected pair — the
-- direction that would require a non-null witness the type system does not
-- have. (Nothing vs Nothing? are distinguished upstream: they carry distinct
-- nullabilities, so this lattice keeps them apart.)

namespace ParserProofs

inductive Nullability where
  | nonNull
  | nullable
  | platformType
  deriving DecidableEq

/-- The nullability subtyping relation, mirroring
    `TypeSystem.nullabilitySubtype`. -/
def nullabilitySubtype : Nullability → Nullability → Bool
  | lhs, rhs =>
      if lhs == rhs then true
      else if lhs == .nonNull && rhs == .nullable then true
      else if lhs == .platformType then true
      else if rhs == .platformType then true
      else false

/-- Reflexivity: every nullability is its own subtype. -/
theorem nullabilitySubtype_refl (n : Nullability) :
    nullabilitySubtype n n = true := by
  cases n <;> rfl

/-- Non-null widens to nullable. -/
theorem nonnull_widens_to_nullable :
    nullabilitySubtype .nonNull .nullable = true := rfl

/-- Nullable does NOT narrow to non-null: the reverse direction requires a
    non-null witness and is the unique rejected pair. -/
theorem nullable_not_subtype_of_nonnull :
    nullabilitySubtype .nullable .nonNull = false := rfl

/-- The rejected pair is unique: every other combination is accepted. -/
theorem only_nullable_to_nonnull_rejected (lhs rhs : Nullability) :
    nullabilitySubtype lhs rhs = false → lhs = .nullable ∧ rhs = .nonNull := by
  cases lhs <;> cases rhs <;> simp [nullabilitySubtype] <;> intro h <;> cases h

/-- Platform types are flexible as a source. -/
theorem platform_source_accepted (rhs : Nullability) :
    nullabilitySubtype .platformType rhs = true := by
  cases rhs <;> rfl

/-- Platform types are flexible as a target. -/
theorem platform_target_accepted (lhs : Nullability) :
    nullabilitySubtype lhs .platformType = true := by
  cases lhs <;> rfl

end ParserProofs

-- KUU-4896: least-upper-bound nullability reapplication. After the non-null
-- lub is computed, the result is wrapped nullable exactly when some input was
-- nullable-capable and the base does not already carry nullability through
-- its own type-parameter capability. The proof fragment pins down where the
-- decision is exact: a marked-nullable input always forces the wrap, no
-- nullable input never does, and only the unmarked-capable case defers to the
-- base's own capability (an approximation boundary documented in the proof).

namespace ParserProofs

/-- Whether the lub result is wrapped nullable. -/
inductive LubWrap where
  | plain
  | wrapped
  deriving DecidableEq

/-- The reapplication decision.
    - `anyMarked`: some input is explicitly `.nullable`.
    - `anyCapable`: some input is null-capable through a type parameter.
    - `baseCapable`: the computed non-null base is itself null-capable. -/
def lubWrapDecision (anyMarked anyCapable baseCapable : Bool) : LubWrap :=
  if !anyMarked && !anyCapable then
    .plain
  else if !anyMarked && baseCapable then
    .plain
  else
    .wrapped

/-- No nullable input of either kind: the lub stays non-null — exact. -/
theorem no_nullable_input_no_wrap (baseCapable : Bool) :
    lubWrapDecision false false baseCapable = .plain := by
  cases baseCapable <;> rfl

/-- A marked-nullable input always wraps, regardless of capability — exact. -/
theorem marked_nullable_always_wraps (anyCapable baseCapable : Bool) :
    lubWrapDecision true anyCapable baseCapable = .wrapped := by
  cases anyCapable <;> cases baseCapable <;> rfl

/-- The approximation boundary: capability-only inputs wrap exactly when the
    base cannot already hold null. -/
theorem capable_input_defers_to_base (baseCapable : Bool) :
    lubWrapDecision false true baseCapable =
      (if baseCapable then .plain else .wrapped) := by
  cases baseCapable <;> rfl

/-- Wrapping never happens without either kind of nullable input. -/
theorem wrap_requires_nullable_input (anyMarked anyCapable baseCapable : Bool)
    (h : lubWrapDecision anyMarked anyCapable baseCapable = .wrapped) :
    anyMarked || anyCapable := by
  cases anyMarked <;> cases anyCapable <;> cases baseCapable <;>
    simp [lubWrapDecision] at h ⊢

end ParserProofs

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
