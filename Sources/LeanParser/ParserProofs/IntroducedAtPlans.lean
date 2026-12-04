set_option warningAsError true

namespace ParserProofs.IntroducedAtPlans

structure Parameter where
  versionCode : Nat
  hasDefault : Bool
  isVararg : Bool
  deriving Repr, DecidableEq

structure Plan where
  indices : List Nat
  preservesDefaults : Bool
  deriving Repr, DecidableEq

def parseParams : List UInt8 → Nat → List Parameter
  | _, 0 => []
  | flags :: rankLo :: rankHi :: rest, count + 1 =>
    let flagsNat := flags.toNat
    ⟨if flagsNat % 2 == 1 then rankLo.toNat + rankHi.toNat * 256 else 0,
     (flagsNat / 2) % 2 == 1,
     (flagsNat / 4) % 2 == 1⟩ :: parseParams rest count
  | _, _ + 1 => []

def validParameters (params : List Parameter) : Bool :=
  params.all fun param => param.versionCode == 0 || (param.hasDefault && !param.isVararg)

def retainAt (threshold : Option Nat) (param : Parameter) : Bool :=
  if param.versionCode == 0 then
    true
  else
    match threshold with
    | none => false
    | some rank => param.versionCode != 0 && param.versionCode - 1 ≤ rank

def retainedIndicesFrom (params : List Parameter) (threshold : Option Nat) (index : Nat) : List Nat :=
  match params with
  | [] => []
  | param :: rest =>
    if retainAt threshold param then
      index :: retainedIndicesFrom rest threshold (index + 1)
    else
      retainedIndicesFrom rest threshold (index + 1)

def retainedIndices (params : List Parameter) (threshold : Option Nat) : List Nat :=
  retainedIndicesFrom params threshold 0

def containsNat (values : List Nat) (needle : Nat) : Bool :=
  values.any (· == needle)

def stableDefaultIndicesFrom (params : List Parameter) (retained : List Nat) (sourceIndex wrapperIndex : Nat) : Bool :=
  match params with
  | [] => true
  | param :: rest =>
    if containsNat retained sourceIndex then
      (!param.hasDefault || wrapperIndex == sourceIndex) &&
        stableDefaultIndicesFrom rest retained (sourceIndex + 1) (wrapperIndex + 1)
    else
      stableDefaultIndicesFrom rest retained (sourceIndex + 1) wrapperIndex

def stableDefaultIndices (params : List Parameter) (retained : List Nat) : Bool :=
  stableDefaultIndicesFrom params retained 0 0

def thresholds (versionCount : Nat) : List (Option Nat) :=
  none :: ((List.range (versionCount - 1)).map some)

def versionPlansFor : List Parameter → List (Option Nat) → List Plan
  | _, [] => []
  | params, threshold :: rest =>
    let retained := retainedIndices params threshold
    let tail := versionPlansFor params rest
    if stableDefaultIndices params retained then
      ⟨retained, true⟩ :: tail
    else
      tail

def trailingDefaultCount (params : List Parameter) : Nat :=
  let rec loop (remaining : List Parameter) (count : Nat) : Nat :=
    match remaining with
    | [] => count
    | param :: rest =>
      if param.hasDefault then loop rest (count + 1) else count
  loop params.reverse 0

def prefixIndices (count : Nat) : List Nat :=
  List.range count

def jvmPlans (params : List Parameter) : List Plan :=
  let trailing := trailingDefaultCount params
  (List.range trailing).map fun offset =>
    ⟨prefixIndices (params.length - 1 - offset), false⟩

def upsertPlan (plan : Plan) (plans : List Plan) : List Plan :=
  if plans.any fun existing => existing.indices == plan.indices then
    plans.map fun existing =>
      if existing.indices == plan.indices && plan.preservesDefaults && !existing.preservesDefaults then
        plan
      else
        existing
  else
    plans ++ [plan]

def deduplicatePlansFrom (plans acc : List Plan) : List Plan :=
  match plans with
  | [] => acc
  | plan :: rest => deduplicatePlansFrom rest (upsertPlan plan acc)

def deduplicatePlans (plans : List Plan) : List Plan :=
  deduplicatePlansFrom plans []

def overloadPlans (params : List Parameter) (versionCount : Nat) (includeJvmOverloads : Bool) : List Plan :=
  if !validParameters params then
    []
  else
    let base := versionPlansFor params (thresholds versionCount)
    let withJvm := if includeJvmOverloads then base ++ jvmPlans params else base
    deduplicatePlans withJvm

def encodePlan (plan : Plan) : List Nat :=
  [if plan.preservesDefaults then 1 else 0, plan.indices.length] ++ plan.indices

def flatten : List (List Nat) → List Nat
  | [] => []
  | plan :: rest => plan ++ flatten rest

def encodePlans (plans : List Plan) : List Nat :=
  [plans.length] ++ flatten (plans.map encodePlan)

def encodeOverloadPlans (params : List Parameter) (versionCount : Nat) (includeJvmOverloads : Bool) : List Nat :=
  encodePlans (overloadPlans params versionCount includeJvmOverloads)

theorem unversioned_parameters_are_retained_instance :
  overloadPlans [⟨0,false,false⟩, ⟨1,true,false⟩, ⟨2,true,false⟩] 2 false =
    [⟨[0], true⟩, ⟨[0,1], true⟩] := by
  native_decide

theorem duplicate_indices_prefer_default_preserving_plan_instance :
  overloadPlans [⟨0,false,false⟩, ⟨1,true,false⟩] 1 true =
    [⟨[0], true⟩] := by
  native_decide

theorem duplicate_jvm_overload_plans_are_unified_instance :
  overloadPlans [⟨0,false,false⟩, ⟨1,true,false⟩, ⟨2,true,false⟩] 2 true =
    [⟨[0], true⟩, ⟨[0,1], true⟩] := by
  native_decide

theorem shifted_default_positions_reject_version_plan_instance :
  overloadPlans [⟨0,false,false⟩, ⟨1,true,false⟩, ⟨0,true,false⟩] 1 true =
    [⟨[0,1], false⟩, ⟨[0], false⟩] := by
  native_decide

theorem invalid_versioned_vararg_has_no_plans :
    overloadPlans [⟨1,true,true⟩] 1 false = [] := by
  native_decide

end ParserProofs.IntroducedAtPlans
