import Std.Data.HashMap

/-! Type argument diagnostics, explicit assignment, and typealias constructor binding. -/

section
namespace ParserProofs.NamedTypeArgumentDiagnostics

structure Segment where
  argumentCount : Nat
  isEnclosingClassifier : Bool
  expectedCount : Option Nat

inductive Decision where
  | keep
  | rejectQualifier
  | arityExceeded
  deriving DecidableEq

def classify (segment : Segment) (isQualifier isQualified : Bool) : Decision :=
  if segment.argumentCount == 0 then .keep
  else if isQualifier && !segment.isEnclosingClassifier then .rejectQualifier
  else if isQualified && (segment.expectedCount.any (· < segment.argumentCount)) then
    .arityExceeded
  else .keep

def plan (segments : List Segment) : List Decision :=
  let count := segments.length
  segments.mapIdx fun index segment => classify segment (index + 1 < count) (count > 1)

theorem plan_length (segments : List Segment) : (plan segments).length = segments.length := by
  simp [plan]

theorem plan_in_source_order (segments : List Segment) (index : Nat)
    (inBounds : index < segments.length) :
    (plan segments)[index]'(by simpa [plan_length] using inBounds) =
      classify segments[index] (index + 1 < segments.length) (segments.length > 1) := by
  simp [plan]

theorem empty_arguments_keep (enclosing : Bool) (expected : Option Nat)
    (isQualifier isQualified : Bool) :
    classify ⟨0, enclosing, expected⟩ isQualifier isQualified = .keep := by
  simp [classify]

theorem qualifier_rejection_precedes_arity (actual : Nat) (positive : actual ≠ 0)
    (expected : Option Nat) (isQualified : Bool) :
    classify ⟨actual, false, expected⟩ true isQualified = .rejectQualifier := by
  simp [classify, positive]

theorem arity_requires_resolved_segment (actual : Nat) (enclosing isQualifier isQualified : Bool) :
    classify ⟨actual, enclosing, none⟩ isQualifier isQualified ≠ .arityExceeded := by
  simp only [classify, Option.any, Bool.and_false, Bool.false_eq_true, ↓reduceIte]
  split <;> simp
  split <;> simp

theorem single_segment_keeps_arguments (segment : Segment) : plan [segment] = [.keep] := by
  simp [plan, List.mapIdx, List.mapIdx.go, classify]

theorem resolved_arity_exceeded_iff (actual expected : Nat) (positive : actual ≠ 0)
    (isQualifier : Bool) :
    classify ⟨actual, true, some expected⟩ isQualifier true = .arityExceeded ↔ expected < actual := by
  simp [classify, positive]

end ParserProofs.NamedTypeArgumentDiagnostics
end

section
set_option warningAsError true

namespace ParserProofs.ExplicitTypeArgumentAssignment

def constructorOffset (hasConstructorOwner : Bool) (enclosingOwnerTypeParameterCount : Nat) : Nat :=
  if hasConstructorOwner then enclosingOwnerTypeParameterCount else 0

def explicitTypeArgumentOffset
    (isConstructor hasConstructorOwner : Bool)
    (enclosingOwnerTypeParameterCount memberClassTypeParameterCount : Nat) : Nat :=
  if isConstructor then
    constructorOffset hasConstructorOwner enclosingOwnerTypeParameterCount
  else
    memberClassTypeParameterCount

def planFrom
    (validities : List Bool) (index offset typeParameterCount : Nat) : List (Option Nat) :=
  match validities with
  | [] => []
  | valid :: rest =>
    let target := offset + index
    let assignment := if valid && target < typeParameterCount then some target else none
    assignment :: planFrom rest (index + 1) offset typeParameterCount

def assignmentTargets (validities : List Bool) (offset typeParameterCount : Nat) : List (Option Nat) :=
  planFrom validities 0 offset typeParameterCount

def plan
    (validities : List Bool)
    (isConstructor hasConstructorOwner : Bool)
    (enclosingOwnerTypeParameterCount memberClassTypeParameterCount typeParameterCount : Nat) : List (Option Nat) :=
  assignmentTargets validities
    (explicitTypeArgumentOffset isConstructor hasConstructorOwner
      enclosingOwnerTypeParameterCount memberClassTypeParameterCount)
    typeParameterCount

theorem constructor_without_owner_starts_at_zero (enclosingOwnerTypeParameterCount memberClassTypeParameterCount : Nat) :
    explicitTypeArgumentOffset true false enclosingOwnerTypeParameterCount memberClassTypeParameterCount = 0 := rfl

theorem constructor_with_owner_skips_enclosing_parameters
    (enclosingOwnerTypeParameterCount memberClassTypeParameterCount : Nat) :
    explicitTypeArgumentOffset true true enclosingOwnerTypeParameterCount memberClassTypeParameterCount =
      enclosingOwnerTypeParameterCount := rfl

theorem member_function_skips_class_parameters
    (enclosingOwnerTypeParameterCount memberClassTypeParameterCount : Nat) :
    explicitTypeArgumentOffset false true enclosingOwnerTypeParameterCount memberClassTypeParameterCount =
      memberClassTypeParameterCount := rfl

theorem planFrom_length
    (validities : List Bool) (index offset typeParameterCount : Nat) :
    (planFrom validities index offset typeParameterCount).length = validities.length := by
  induction validities generalizing index with
  | nil => rfl
  | cons valid rest ih =>
    simp [planFrom, ih]

theorem plan_length
    (validities : List Bool)
    (isConstructor hasConstructorOwner : Bool)
    (enclosingOwnerTypeParameterCount memberClassTypeParameterCount typeParameterCount : Nat) :
    (plan validities isConstructor hasConstructorOwner
      enclosingOwnerTypeParameterCount memberClassTypeParameterCount typeParameterCount).length = validities.length := by
  simp [plan, assignmentTargets, planFrom_length]

theorem planFrom_getElem?
    (validities : List Bool) (index offset typeParameterCount pos : Nat) :
    (planFrom validities index offset typeParameterCount)[pos]? =
      match validities[pos]? with
      | none => none
      | some valid =>
        let target := offset + (index + pos)
        some (if valid && target < typeParameterCount then some target else none) := by
  induction validities generalizing index pos with
  | nil =>
    simp [planFrom]
  | cons valid rest ih =>
    cases pos with
    | zero =>
      simp [planFrom]
    | succ pos' =>
      simp [planFrom, ih (index + 1) pos', Nat.add_assoc, Nat.add_comm 1 pos']

theorem assigned_target_is_offset_plus_index
    (validities : List Bool)
    (isConstructor hasConstructorOwner : Bool)
    (enclosingOwnerTypeParameterCount memberClassTypeParameterCount typeParameterCount pos : Nat)
    (hValid : validities[pos]? = some true)
    (hInRange :
      explicitTypeArgumentOffset isConstructor hasConstructorOwner
        enclosingOwnerTypeParameterCount memberClassTypeParameterCount + pos < typeParameterCount) :
    (plan validities isConstructor hasConstructorOwner
      enclosingOwnerTypeParameterCount memberClassTypeParameterCount typeParameterCount)[pos]? =
      some (some (explicitTypeArgumentOffset isConstructor hasConstructorOwner
        enclosingOwnerTypeParameterCount memberClassTypeParameterCount + pos)) := by
  simp [plan, assignmentTargets, planFrom_getElem?, hValid, hInRange]

theorem placeholder_preserves_position_without_assigning
    (validities : List Bool)
    (isConstructor hasConstructorOwner : Bool)
    (enclosingOwnerTypeParameterCount memberClassTypeParameterCount typeParameterCount pos : Nat)
    (hInvalid : validities[pos]? = some false) :
    (plan validities isConstructor hasConstructorOwner
      enclosingOwnerTypeParameterCount memberClassTypeParameterCount typeParameterCount)[pos]? =
      some none := by
  simp [plan, assignmentTargets, planFrom_getElem?, hInvalid]

theorem excess_arguments_and_everything_after_them_are_unassigned
    (validities : List Bool)
    (isConstructor hasConstructorOwner : Bool)
    (enclosingOwnerTypeParameterCount memberClassTypeParameterCount typeParameterCount pos : Nat)
    (valid : Bool)
    (hPresent : validities[pos]? = some valid)
    (hOutOfRange :
      typeParameterCount ≤
        explicitTypeArgumentOffset isConstructor hasConstructorOwner
          enclosingOwnerTypeParameterCount memberClassTypeParameterCount + pos) :
    (plan validities isConstructor hasConstructorOwner
      enclosingOwnerTypeParameterCount memberClassTypeParameterCount typeParameterCount)[pos]? =
      some none := by
  have hNotLt :
      ¬ (explicitTypeArgumentOffset isConstructor hasConstructorOwner
        enclosingOwnerTypeParameterCount memberClassTypeParameterCount + pos < typeParameterCount) :=
    Nat.not_lt.mpr hOutOfRange
  simp [plan, assignmentTargets, planFrom_getElem?, hPresent, hNotLt]

end ParserProofs.ExplicitTypeArgumentAssignment
end

section
namespace ParserProofs.TypeAliasConstructorBinding

inductive Source where
  | owner (index : Nat)
  | specialized (index : Nat)
  deriving DecidableEq, Repr

structure Step where
  destination : Nat
  source : Source
  deriving DecidableEq, Repr

def ownerStep (present : Bool) (index : Nat) : Option Step :=
  if present then some ⟨index, .owner index⟩ else none

def constructorStep (classCount : Nat) (specializedSlots : Std.HashMap UInt64 Nat)
    (index : Nat) (symbol : UInt64) : Option Step :=
  if index < classCount then none
  else (specializedSlots[symbol]?).map fun source => ⟨index, .specialized source⟩

def plan (classCount : Nat) (ownerPresent : Array Bool)
    (original specialized : Array UInt64) : Array Step :=
  let specializedSlots := (Array.range specialized.size).foldl
    (fun slots index => slots.insert (specialized.getD index 0) index)
    ({} : Std.HashMap UInt64 Nat)
  let ownerSteps := (Array.range (min ownerPresent.size original.size)).filterMap
    fun index => ownerStep (ownerPresent.getD index false) index
  let constructorSteps := (Array.range original.size).filterMap
    fun index => constructorStep classCount specializedSlots index (original.getD index 0)
  ownerSteps ++ constructorSteps

theorem starHasNoBinding (index : Nat) :
    ownerStep false index = none := rfl

theorem ownerParameterIsNotForwarded (classCount index : Nat)
    (slots : Std.HashMap UInt64 Nat) (symbol : UInt64) (owner : index < classCount) :
    constructorStep classCount slots index symbol = none := by
  simp [constructorStep, owner]

end ParserProofs.TypeAliasConstructorBinding
end
