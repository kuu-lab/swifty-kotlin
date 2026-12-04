set_option warningAsError true

namespace ParserProofs.JvmOverloadsPlan

structure ParameterPlan where
  kept : List Nat
  omitted : List Nat
  deriving Repr, DecidableEq

def positionsFrom (bytes : List UInt8) (index : Nat) : List Nat :=
  match bytes with
  | [] => []
  | byte :: rest =>
    if byte != 0 then
      index :: positionsFrom rest (index + 1)
    else
      positionsFrom rest (index + 1)

def defaultPositions (bytes : List UInt8) : List Nat :=
  positionsFrom bytes 0

def omittedFrom (bytes : List UInt8) (threshold index : Nat) : List Nat :=
  match bytes with
  | [] => []
  | byte :: rest =>
    if byte != 0 && threshold ≤ index then
      index :: omittedFrom rest threshold (index + 1)
    else
      omittedFrom rest threshold (index + 1)

def omittedIndices (bytes : List UInt8) (threshold : Nat) : List Nat :=
  omittedFrom bytes threshold 0

def containsNat (values : List Nat) (needle : Nat) : Bool :=
  values.any (· == needle)

def keptFrom (bytes : List UInt8) (omitted : List Nat) (index : Nat) : List Nat :=
  match bytes with
  | [] => []
  | _ :: rest =>
    if containsNat omitted index then
      keptFrom rest omitted (index + 1)
    else
      index :: keptFrom rest omitted (index + 1)

def keptIndices (bytes : List UInt8) (omitted : List Nat) : List Nat :=
  keptFrom bytes omitted 0

/-- One wrapper plan: every default-valued position at or after `threshold` is
    omitted, and all other value-parameter positions are kept in source order. -/
def planAt (bytes : List UInt8) (threshold : Nat) : ParameterPlan :=
  let omitted := omittedIndices bytes threshold
  ⟨keptIndices bytes omitted, omitted⟩

def plansForThresholds (bytes : List UInt8) : List Nat → List ParameterPlan
  | [] => []
  | threshold :: rest => planAt bytes threshold :: plansForThresholds bytes rest

/-- Wrapper plans in production order: rightmost default position first, then
    progressively earlier positions. -/
def overloadPlans (bytes : List UInt8) : List ParameterPlan :=
  plansForThresholds bytes (defaultPositions bytes).reverse

def encodePlan (plan : ParameterPlan) : List Nat :=
  [plan.kept.length, plan.omitted.length] ++ plan.kept ++ plan.omitted

def flatten : List (List Nat) → List Nat
  | [] => []
  | x :: rest => x ++ flatten rest

def encodePlans (plans : List ParameterPlan) : List Nat :=
  [plans.length] ++ flatten (plans.map encodePlan)

def encodeOverloadPlans (bytes : List UInt8) : List Nat :=
  encodePlans (overloadPlans bytes)

theorem alternating_positions_partition_instance :
    overloadPlans [1,0,1,0,1] =
      [⟨[0,1,2,3], [4]⟩,
       ⟨[0,1,3], [2,4]⟩,
       ⟨[1,3], [0,2,4]⟩] := by
  native_decide

theorem required_parameters_remain_in_order_instance :
    overloadPlans [0,1,0,1,0] =
      [⟨[0,1,2,4], [3]⟩,
       ⟨[0,2,4], [1,3]⟩] := by
  native_decide

theorem trailing_and_leading_defaults_instance :
    overloadPlans [1,0,0,1] =
      [⟨[0,1,2], [3]⟩,
       ⟨[1,2], [0,3]⟩] := by
  native_decide

theorem no_defaults_has_no_wrappers :
    overloadPlans [0,0,0] = [] := by
  native_decide

end ParserProofs.JvmOverloadsPlan
