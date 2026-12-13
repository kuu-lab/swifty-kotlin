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

theorem assigned_target_is_offset_plus_index_instance :
    plan [true] false false 0 2 3 = [some 2] ∧
    plan [true] true true 1 0 3 = [some 1] ∧
    plan [true] true false 1 0 3 = [some 0] := by native_decide

theorem placeholder_preserves_position_without_assigning_instance :
    plan [true, false, true] false false 0 1 4 = [some 1, none, some 3] := by native_decide

theorem excess_arguments_and_everything_after_them_are_unassigned_instance :
    plan [true, true, true] false false 0 1 3 = [some 1, some 2, none] ∧
    plan [false, true, true] false false 0 1 3 = [none, some 2, none] := by native_decide

end ParserProofs.ExplicitTypeArgumentAssignment
