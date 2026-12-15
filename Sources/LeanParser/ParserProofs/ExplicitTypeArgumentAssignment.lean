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
