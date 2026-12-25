section

/- Original module: TypeRelationRules. -/

-- KUU-4885: independent decision rules for subtyping over a well-formed
-- type model — nullable types, type variables, function types, and nominal
-- types — with the contract for error types separated from ordinary type
-- relations, and undecided results of the bounded implementation
-- contractually distinct from negative ones. Nominal arguments are compared
-- by fueled structural equality; the approximation boundary is the fuel
-- parameter itself.

namespace ParserProofs

inductive Ty where
  | nominal (id : Nat) (args : List Ty) (nullable : Bool)
  | var (id : Nat) (nullable : Bool)
  | fn (params : List Ty) (ret : Ty) (nullable : Bool)
  | errorTy

/-- The undecided contract. -/
inductive Verdict where
  | yes | no | undecided
  deriving DecidableEq

/-- Conjunction of tri-state verdicts for equality-style comparisons:
    negative dominates undecided (a definite mismatch is decisive). -/
def andVerdict : Verdict → Verdict → Verdict
  | .no, _ => .no
  | _, .no => .no
  | .undecided, _ => .undecided
  | _, .undecided => .undecided
  | _, _ => .yes

/-- Fueled structural equality as a verdict: fuel exhaustion is undecided,
    never a negative. -/
def tyEqV : Nat → Ty → Ty → Verdict
  | 0, _, _ => .undecided
  | fuel + 1, .nominal a aa na, .nominal b ab nb =>
      if a != b || na != nb || aa.length != ab.length then .no
      else (aa.zip ab).foldl (fun acc p => andVerdict acc (tyEqV fuel p.1 p.2)) .yes
  | _ + 1, .var a na, .var b nb => if a == b && na == nb then .yes else .no
  | fuel + 1, .fn pa ra na, .fn pb rb nb =>
      if na != nb || pa.length != pb.length then .no
      else
        andVerdict (tyEqV fuel ra rb)
          ((pa.zip pb).foldl (fun acc p => andVerdict acc (tyEqV fuel p.1 p.2)) .yes)
  | _ + 1, .errorTy, .errorTy => .yes
  | _ + 1, _, _ => .no

/-- Declared nominal edges. -/
structure NominalEnv where
  edges : List (Nat × Nat)

/-- Tri-state combination: a positive witness wins; undecided dominates a
    definite negative, so truncation is never laundered into `no`. -/
def combineVerdict : Verdict → Verdict → Verdict
  | .yes, _ => .yes
  | _, .yes => .yes
  | .undecided, _ => .undecided
  | _, .undecided => .undecided
  | _, _ => .no

/-- Nominal reachability through declared edges, bounded — undecided on
    exhaustion rather than negative. -/
def reachableV (env : NominalEnv) : Nat → Nat → Nat → Verdict
  | 0, sub, sup => if sub == sup then .yes else .undecided
  | fuel + 1, sub, sup =>
      if sub == sup then .yes
      else
        (env.edges.filter fun e => e.1 == sub).foldl
          (fun acc e => combineVerdict acc (reachableV env fuel e.2 sup)) .no

/-- Subtyping over the model. Error types are never related to anything —
    including themselves. Fuel exhaustion is undecided end-to-end: the
    structural comparisons are verdict-valued, so truncation cannot be
    laundered into a negative answer at any depth. -/
def subtype (env : NominalEnv) (fuel : Nat) : Ty → Ty → Verdict
  | .errorTy, _ => .no
  | _, .errorTy => .no
  | .nominal a argsA nA, .nominal b argsB nB =>
      if nA && !nB then .no
      else
        if a == b then
          -- Same nominal id: only the arguments decide. Reachability is
          -- reflexive, so falling through would accept mismatched arguments.
          if argsA.length != argsB.length then .no
          else (argsA.zip argsB).foldl (fun acc p => andVerdict acc (tyEqV fuel p.1 p.2)) .yes
        else
          match fuel with
          | 0 => .undecided
          | fuel' + 1 => reachableV env fuel' a b
  | .var a nA, .var b nB =>
      if a == b then
        if nA && !nB then .no else .yes
      else .no
  | .fn pA rA nA, .fn pB rB nB =>
      if nA && !nB then .no
      else
        if pA.length != pB.length then .no
        else
          andVerdict (tyEqV fuel rA rB)
            ((pA.zip pB).foldl (fun acc p => andVerdict acc (tyEqV fuel p.1 p.2)) .yes)
  | _, _ => .no

/-- Reflexivity for non-null nominals. -/
theorem nominal_refl :
    subtype ⟨[]⟩ 10 (.nominal 1 [] false) (.nominal 1 [] false) = .yes := rfl

/-- Nullable-to-nonNull is rejected. -/
theorem nominal_nullable_not_subtype_of_nonnull :
    subtype ⟨[]⟩ 10 (.nominal 1 [] true) (.nominal 1 [] false) = .no := rfl

/-- Error types are excluded in both directions, even against themselves. -/
theorem error_never_related :
    subtype ⟨[]⟩ 10 .errorTy .errorTy = .no
    ∧ subtype ⟨[]⟩ 10 .errorTy (.nominal 1 [] false) = .no
    ∧ subtype ⟨[]⟩ 10 (.nominal 1 [] false) .errorTy = .no := ⟨rfl, rfl, rfl⟩

/-- Zero fuel on a non-trivial nominal comparison is undecided — distinct
    from both yes and no. -/
theorem zero_fuel_undecided :
    subtype ⟨[(1, 2)]⟩ 0 (.nominal 1 [] false) (.nominal 3 [] false) = .undecided := by
  simp [subtype]

/-- Undecided is not yes. -/
theorem undecided_ne_yes : Verdict.undecided ≠ Verdict.yes := by simp

/-- Undecided is not no either — the three outcomes are exhaustive and
    disjoint, so a bounded implementation cannot launder truncation into a
    negative answer. -/
theorem undecided_ne_no : Verdict.undecided ≠ Verdict.no := by simp

/-- Declared edges give reachability subtyping. -/
theorem nominal_edge_reachable :
    subtype ⟨[(1, 2)]⟩ 10 (.nominal 1 [] false) (.nominal 2 [] false) = .yes := by
  simp [subtype, reachableV, combineVerdict]

/-- Function types: identical shape relates. -/
theorem fn_shape_refl :
    subtype ⟨[]⟩ 10
      (.fn [.nominal 1 [] false] (.nominal 2 [] false) false)
      (.fn [.nominal 1 [] false] (.nominal 2 [] false) false) = .yes := by
  simp [subtype, tyEqV, andVerdict]

/-- Regression: the same nominal id with DIFFERENT arguments is rejected —
    reflexive reachability must not accept mismatched arguments. -/
theorem same_nominal_mismatched_args_rejected :
    subtype ⟨[]⟩ 10
      (.nominal 1 [.nominal 2 [] false] false)
      (.nominal 1 [.nominal 3 [] false] false) = .no := by
  simp [subtype, tyEqV, andVerdict]

/-- Regression: exhausted fuel is undecided, not negative — deep in the
    comparison as well as at the top. -/
theorem deep_fuel_exhaustion_undecided :
    subtype ⟨[(1, 2)]⟩ 1
      (.nominal 1 [] false) (.nominal 2 [] false) ≠ Verdict.no := by
  simp [subtype, reachableV]

/-- Type variables relate only to themselves with compatible nullability. -/
theorem var_refl_and_mismatch :
    subtype ⟨[]⟩ 10 (.var 0 false) (.var 0 false) = .yes
    ∧ subtype ⟨[]⟩ 10 (.var 0 false) (.var 1 false) = .no
    ∧ subtype ⟨[]⟩ 10 (.var 0 true) (.var 0 false) = .no := ⟨rfl, rfl, rfl⟩

end ParserProofs

section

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

end


section

-- KUU-4898: use-site projection subtyping. Star and invalid projections are
-- settled structurally; matched in/out/invariant pairs query the type oracle
-- in the direction their polarity dictates, and mismatched polarities are
-- rejected so no substitution may widen the read/write allowance.

namespace ParserProofs

/-- The use-site projection shape (the payload type is the oracle's concern). -/
inductive ProjectionKind where
  | invariant
  | out
  | input  -- `in`
  | star
  | invalid
  deriving DecidableEq

/-- The oracle directions the comparison needs: forward is `left <: right`
    on the payload types, backward the reverse. -/
structure ProjectionOracle where
  forward : Bool
  backward : Bool

/-- Acceptance for a matched pair of projections. -/
def pairAccepted : ProjectionKind → ProjectionKind → ProjectionOracle → Bool
  | .invariant, .invariant, oracle => oracle.forward && oracle.backward
  | .invariant, .out, oracle => oracle.forward
  | .invariant, .input, oracle => oracle.backward
  | .out, .out, oracle => oracle.forward
  | .input, .input, oracle => oracle.backward
  | _, _, _ => false

/-- Full projection subtyping mirroring `isProjectionSubtype`: a star target
    accepts everything except an invalid source; invalid on either side is
    rejected; a star source is rejected for non-star targets. -/
def projectionSubtype (lhs rhs : ProjectionKind) (oracle : ProjectionOracle) : Bool :=
  match rhs with
  | .star => lhs != .invalid
  | .invalid => false
  | _ =>
      match lhs with
      | .star => false
      | .invalid => false
      | l => pairAccepted l rhs oracle

/-- A star target admits any valid source. -/
theorem star_target_admits (oracle : ProjectionOracle) :
    projectionSubtype .invariant .star oracle = true ∧
    projectionSubtype .out .star oracle = true ∧
    projectionSubtype .input .star oracle = true := ⟨rfl, rfl, rfl⟩

/-- An invalid source is never admitted, even by a star target. -/
theorem invalid_source_rejected (rhs : ProjectionKind) (oracle : ProjectionOracle) :
    projectionSubtype .invalid rhs oracle = false := by
  cases rhs <;> rfl

/-- Mismatched polarities are rejected: an `out` source cannot flow into an
    `in` target regardless of the oracle. -/
theorem polarity_mismatch_rejected (oracle : ProjectionOracle) :
    projectionSubtype .out .input oracle = false ∧
    projectionSubtype .input .out oracle = false := ⟨rfl, rfl⟩

/-- Invariant-invariant requires both directions: either alone is
    insufficient, preventing one-sided widening substitutions. -/
theorem invariant_requires_both (forward backward : Bool) :
    projectionSubtype .invariant .invariant ⟨forward, backward⟩ = (forward && backward) := rfl

/-- The contravariant pair uses only the reversed oracle direction. -/
theorem in_pair_uses_backward (forward backward : Bool) :
    projectionSubtype .input .input ⟨forward, backward⟩ = backward := rfl

/-- The covariant pair uses only the forward oracle direction. -/
theorem out_pair_uses_forward (forward backward : Bool) :
    projectionSubtype .out .out ⟨forward, backward⟩ = forward := rfl

end ParserProofs

end

end

section

/- Original module: NullabilityRules. -/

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

end
