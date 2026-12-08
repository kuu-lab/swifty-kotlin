import Std.Data.HashMap
import Std.Data.HashSet

set_option warningAsError true

/-!
# JVM repeatable annotation grouping (KUU-4980)

Plans how an ordered list of annotation descriptors is emitted into a
classfile: single uses pass through in place, repeated uses of one descriptor
are grouped into a container annotation. Descriptor equality is decided by the
host through interned numeric ids; the ordering and error classification
decisions are made here.

Properties fixed by evaluation below: first-appearance order of descriptors,
in-group original order, single pass-through, missing-container errors, and
the explicit-container conflict.
-/

namespace ParserProofs.JVMRepeatableAnnotations

inductive Item where
  | single (index : Nat)
  | container (members : List Nat)
  deriving DecidableEq, Repr

inductive PlanError where
  | missingContainer (descriptor : Nat)
  | explicitContainerMixed (descriptor : Nat)
  deriving DecidableEq, Repr

inductive PlanResult where
  | success (items : List Item)
  | failure (error : PlanError)
  deriving DecidableEq, Repr

/-- First-appearance order of descriptor ids. -/
def collectOrder (ids : List Nat) : List Nat := Id.run do
  let mut seen : Std.HashSet Nat := {}
  let mut reversed : List Nat := []
  for id in ids do
    if !seen.contains id then
      seen := seen.insert id
      reversed := id :: reversed
  return reversed.reverse

/-- Indices of one descriptor id in the use list, in original order. -/
def indexLoop : List Nat → Nat → Nat → List Nat → List Nat
  | [], _, _, acc => acc.reverse
  | id :: rest, target, pos, acc =>
    if id == target then indexLoop rest target (pos + 1) (pos :: acc)
    else indexLoop rest target (pos + 1) acc

def groupIndices (ids : List Nat) (target : Nat) : List Nat := indexLoop ids target 0 []

/-- Plan the emission for annotation descriptor ids `ids`. `containerOf` maps
    a descriptor id to its container id, or 0 when no container exists. -/
def plan (ids : List Nat) (containerOf : Nat → Nat) : PlanResult := Id.run do
  let mut seen : Std.HashSet Nat := {}
  let mut orderReversed : List Nat := []
  let mut membersByDescriptor : Std.HashMap Nat (List Nat) := {}
  for (id, index) in ids.zipIdx do
    if !seen.contains id then
      seen := seen.insert id
      orderReversed := id :: orderReversed
    membersByDescriptor := membersByDescriptor.insert id (index :: membersByDescriptor.getD id [])
  let mut itemsReversed : List Item := []
  for descriptor in orderReversed.reverse do
    let members := (membersByDescriptor.getD descriptor []).reverse
    match members with
    | [] => pure ()
    | [index] =>
      itemsReversed := .single index :: itemsReversed
    | _ =>
      let container := containerOf descriptor
      if container == 0 then
        return .failure (.missingContainer descriptor)
      else if seen.contains container then
        return .failure (.explicitContainerMixed descriptor)
      else
        itemsReversed := .container members :: itemsReversed
  return .success itemsReversed.reverse

private def lookup (containers : List Nat) (descriptor : Nat) : Nat :=
  containers.getD (descriptor - 1) 0

-- First-appearance order is preserved across interleaved descriptors.
theorem first_appearance_order :
    collectOrder [5, 2, 5, 9, 2] = [5, 2, 9] ∧
    collectOrder [] = [] ∧
    collectOrder [1, 1, 1] = [1] := by native_decide

-- Group members keep their original relative order.
theorem group_members_in_original_order :
    groupIndices [5, 2, 5, 9, 2, 5] 5 = [0, 2, 5] ∧
    groupIndices [5, 2, 5, 9, 2, 5] 9 = [3] ∧
    groupIndices [5, 2] 7 = [] := by native_decide

-- Single uses pass through in place.
theorem single_use_passes_through :
    plan [1, 2, 3] (lookup []) = .success [.single 0, .single 1, .single 2] := by native_decide

-- Repeated uses group member indices in original order.
theorem repeated_use_groups_in_order :
    plan [1, 2, 1, 2, 1] (lookup [10, 20]) =
      .success [.container [0, 2, 4], .container [1, 3]] := by native_decide

-- Mixed single and repeated descriptors keep first-appearance output order.
theorem mixed_single_and_repeated :
    plan [1, 2, 1, 3] (lookup [10]) =
      .success [.container [0, 2], .single 1, .single 3] := by native_decide

-- A repeated descriptor without a container is an error naming it.
theorem missing_container_is_an_error :
    plan [1, 1] (lookup []) = .failure (.missingContainer 1) ∧
    plan [2, 1, 1] (lookup []) = .failure (.missingContainer 1) := by native_decide

-- A repeated annotation and its explicit container cannot be used together.
theorem explicit_container_conflict :
    plan [1, 10, 1] (lookup [10]) = .failure (.explicitContainerMixed 1) := by native_decide

-- The first failing descriptor in first-appearance order wins.
theorem first_failure_in_order_wins :
    plan [3, 3, 1, 1] (lookup []) = .failure (.missingContainer 3) := by native_decide

end ParserProofs.JVMRepeatableAnnotations
