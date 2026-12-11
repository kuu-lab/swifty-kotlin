set_option warningAsError true

namespace ParserProofs.DestinationHOFBound

/-- Destination-taking collection HOFs handled by the member-call fast path.
    The order is part of the typed bridge contract with Swift. -/
inductive Callee where
  | filterTo | filterNotTo | mapTo | flatMapTo | mapNotNullTo
  | mapIndexedTo | mapIndexedNotNullTo | flatMapIndexedTo
  | associateTo | filterIndexedTo | mapKeysTo | mapValuesTo
  deriving DecidableEq

/-- The nominal destination upper bound selected for a call. -/
inductive Bound where
  | mutableCollection | mutableMap
  deriving DecidableEq

/-- The projection carried by one destination type argument. `missing` is
    outside Kotlin's type system; it lets the bridge represent a short
    argument list without inventing a type. -/
inductive Projection where
  | invariant | out | «in» | star | missing
  deriving DecidableEq

/-- Swift owns type identity. Lean therefore returns only whether the source
    projection must be consumed, replaced by `Nothing`, or ignored because it
    is outside the selected bound's arity. -/
inductive ArgumentPlan where
  | useProjection | nothing | unused
  deriving DecidableEq

structure Plan where
  bound : Bound
  arity : Nat
  argument0 : ArgumentPlan
  argument1 : ArgumentPlan
  deriving DecidableEq

def requiresMutableMap (callee : Callee) (isMapReceiver : Bool) : Bool :=
  match callee with
  | .associateTo | .mapKeysTo | .mapValuesTo => true
  | .filterTo | .filterNotTo => isMapReceiver
  | _ => false

def boundForCallee (callee : Callee) (isMapReceiver : Bool) : Bound :=
  if requiresMutableMap callee isMapReceiver then .mutableMap else .mutableCollection

def arity : Bound → Nat
  | .mutableCollection => 1
  | .mutableMap => 2

def projectionAt (count position : Nat) (first second : Projection) : Projection :=
  if position < count then
    if position = 0 then first
    else if position = 1 then second
    else .missing
  else .missing

def projectionPlan : Projection → ArgumentPlan
  | .invariant | .out | .«in» => .useProjection
  | .star | .missing => .nothing

/-- This deliberately keeps the production short-circuit: when the class has
    fewer arguments than the bound arity, even an available leading projection
    is replaced by `Nothing`. -/
def argumentPlanAt (boundArity count position : Nat) (first second : Projection) : ArgumentPlan :=
  if position ≥ boundArity then .unused
  else if count < boundArity then .nothing
  else projectionPlan (projectionAt count position first second)

def plan (callee : Callee) (isMapReceiver : Bool) (count : Nat)
    (first second : Projection) : Plan :=
  let bound := boundForCallee callee isMapReceiver
  let boundArity := arity bound
  ⟨bound, boundArity,
    argumentPlanAt boundArity count 0 first second,
    argumentPlanAt boundArity count 1 first second⟩

theorem associative_bound_is_always_mutable_map (isMapReceiver : Bool) :
    requiresMutableMap .associateTo isMapReceiver = true ∧
      requiresMutableMap .mapKeysTo isMapReceiver = true ∧
      requiresMutableMap .mapValuesTo isMapReceiver = true := by
  cases isMapReceiver <;> decide

theorem filter_bound_depends_on_map_receiver (isMapReceiver : Bool) :
    requiresMutableMap .filterTo isMapReceiver = isMapReceiver ∧
      requiresMutableMap .filterNotTo isMapReceiver = isMapReceiver := by
  cases isMapReceiver <;> decide

theorem filter_indexed_bound_is_collection (isMapReceiver : Bool) :
    requiresMutableMap .filterIndexedTo isMapReceiver = false := rfl

theorem bound_arity_matches_required_family (callee : Callee) (isMapReceiver : Bool) :
    arity (boundForCallee callee isMapReceiver) =
      if requiresMutableMap callee isMapReceiver then 2 else 1 := by
  by_cases required : requiresMutableMap callee isMapReceiver <;>
    simp [boundForCallee, arity, required]

theorem valued_projections_use_source_type :
    projectionPlan .invariant = .useProjection ∧
      projectionPlan .out = .useProjection ∧
      projectionPlan .«in» = .useProjection := by
  decide

theorem star_and_missing_projections_are_nothing :
    projectionPlan .star = .nothing ∧ projectionPlan .missing = .nothing := by
  decide

theorem insufficient_arguments_are_nothing
    (boundArity count position : Nat) (first second : Projection)
    (inBounds : position < boundArity) (insufficient : count < boundArity) :
    argumentPlanAt boundArity count position first second = .nothing := by
  unfold argumentPlanAt
  have withinArity : ¬ position ≥ boundArity := Nat.not_le_of_gt inBounds
  simp [withinArity, insufficient]

end ParserProofs.DestinationHOFBound
