set_option warningAsError true

namespace ParserProofs.PropertyAccessorSlots

structure AccessorInput where
  inheritedGetterSlot : Option Nat
  inheritedSetterSlot : Option Nat
  mutable : Bool
  deriving BEq, DecidableEq, Repr

structure AccessorAssignment where
  getterSlot : Nat
  setterSlot : Option Nat
  deriving BEq, DecidableEq, Repr

structure AssignmentStep where
  assignment : AccessorAssignment
  nextSlot : Nat
  deriving BEq, DecidableEq, Repr

structure AllocationPlan where
  assignments : List AccessorAssignment
  nextSlot : Nat
  deriving BEq, DecidableEq, Repr

def assignOne (input : AccessorInput) (next : Nat) : AssignmentStep :=
  let getterResult :=
    match input.inheritedGetterSlot with
    | some slot => (slot, next)
    | none => (next, next + 1)
  let getterSlot := getterResult.1
  let nextAfterGetter := getterResult.2
  if input.mutable then
    match input.inheritedSetterSlot with
    | some slot =>
        { assignment := { getterSlot := getterSlot, setterSlot := some slot }, nextSlot := nextAfterGetter }
    | none =>
        { assignment := { getterSlot := getterSlot, setterSlot := some nextAfterGetter }, nextSlot := nextAfterGetter + 1 }
  else
    { assignment := { getterSlot := getterSlot, setterSlot := none }, nextSlot := nextAfterGetter }

def planFrom : List AccessorInput → Nat → AllocationPlan
  | [], next => { assignments := [], nextSlot := next }
  | input :: rest, next =>
      let step := assignOne input next
      let tail := planFrom rest step.nextSlot
      { assignments := step.assignment :: tail.assignments, nextSlot := tail.nextSlot }

def freshCount (input : AccessorInput) : Nat :=
  (if input.inheritedGetterSlot.isSome then 0 else 1) +
    (if input.mutable && !input.inheritedSetterSlot.isSome then 1 else 0)

def totalFreshCount : List AccessorInput → Nat
  | [] => 0
  | input :: rest => freshCount input + totalFreshCount rest

def plan (inputs : List AccessorInput) (next : Nat) : AllocationPlan :=
  planFrom inputs next

theorem inherited_getter_slot_is_preserved (getter setter : Option Nat) (mutable : Bool) (next slot : Nat)
    (h : getter = some slot) :
    (assignOne { inheritedGetterSlot := getter, inheritedSetterSlot := setter, mutable := mutable } next).assignment.getterSlot = slot := by
  cases mutable <;> cases setter <;> simp [assignOne, h]

theorem inherited_setter_slot_is_preserved (input : AccessorInput) (next slot : Nat)
    (hmutable : input.mutable = true) (h : input.inheritedSetterSlot = some slot) :
    (assignOne input next).assignment.setterSlot = some slot := by
  simp [assignOne, hmutable, h]

theorem fresh_getter_uses_next_slot (getter setter : Option Nat) (mutable : Bool) (next : Nat)
    (h : getter = none) :
    (assignOne { inheritedGetterSlot := getter, inheritedSetterSlot := setter, mutable := mutable } next).assignment.getterSlot = next := by
  cases mutable <;> cases setter <;> simp [assignOne, h]

theorem fresh_mutable_setter_follows_fresh_getter (input : AccessorInput) (next : Nat)
    (hmutable : input.mutable = true) (hgetter : input.inheritedGetterSlot = none)
    (hsetter : input.inheritedSetterSlot = none) :
    (assignOne input next).assignment.setterSlot = some ((assignOne input next).assignment.getterSlot + 1) := by
  simp [assignOne, hmutable, hgetter, hsetter]

theorem fresh_mutable_accessor_slots_differ (input : AccessorInput) (next : Nat)
    (hmutable : input.mutable = true) (hgetter : input.inheritedGetterSlot = none)
    (hsetter : input.inheritedSetterSlot = none) :
    (assignOne input next).assignment.setterSlot ≠ some (assignOne input next).assignment.getterSlot := by
  simp [assignOne, hmutable, hgetter, hsetter]

theorem assign_one_next_eq_add_fresh_count (input : AccessorInput) (next : Nat) :
    (assignOne input next).nextSlot = next + freshCount input := by
  cases input with
  | mk getter setter mutable =>
      cases getter <;> cases setter <;> cases mutable <;> simp [assignOne, freshCount, Nat.add_assoc]

theorem plan_next_eq_start_plus_fresh_count : (inputs : List AccessorInput) → (next : Nat) →
    (planFrom inputs next).nextSlot = next + totalFreshCount inputs
  | [], next => rfl
  | input :: rest, next => by
      rw [planFrom, plan_next_eq_start_plus_fresh_count rest (assignOne input next).nextSlot,
        assign_one_next_eq_add_fresh_count]
      simp [totalFreshCount, Nat.add_assoc]

end ParserProofs.PropertyAccessorSlots
