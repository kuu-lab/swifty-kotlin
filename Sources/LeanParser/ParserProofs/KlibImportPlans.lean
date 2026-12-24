import Init.Data.Array.Find

section

namespace ParserProofs.KlibCallArguments

inductive Representation where
  | current
  | pre240
  | legacy
  deriving DecidableEq

structure Layout where
  representation : Representation
  receiverCount : Nat
  deriving DecidableEq

def layout (currentCount pre240Count parameterCount : Nat) : Layout :=
  if currentCount ≠ 0 then ⟨.current, currentCount - parameterCount⟩
  else if pre240Count ≠ 0 then ⟨.pre240, pre240Count - parameterCount⟩
  else ⟨.legacy, 2⟩

inductive ValueAction where
  | supplied
  | useDefault
  | emptyVararg
  | missingParameter
  | missingRequired
  deriving DecidableEq

def valueAction (present : Bool) (parameter : Option (Bool × Bool)) : ValueAction :=
  if present then .supplied
  else match parameter with
    | none => .missingParameter
    | some (hasDefault, isVararg) =>
      if hasDefault then .useDefault else if isVararg then .emptyVararg else .missingRequired

theorem current_takes_precedence (h : currentCount ≠ 0) :
    layout currentCount pre240Count parameterCount = ⟨.current, currentCount - parameterCount⟩ := by
  simp [layout, h]

theorem pre240_takes_precedence_over_legacy (h : pre240Count ≠ 0) :
    layout 0 pre240Count parameterCount = ⟨.pre240, pre240Count - parameterCount⟩ := by
  simp [layout, h]

theorem current_receiver_count_is_bounded (h : currentCount ≠ 0) :
    (layout currentCount pre240Count parameterCount).receiverCount ≤ currentCount := by
  rw [current_takes_precedence h]
  exact Nat.sub_le _ _

theorem pre240_receiver_count_is_bounded (h : pre240Count ≠ 0) :
    (layout 0 pre240Count parameterCount).receiverCount ≤ pre240Count := by
  rw [pre240_takes_precedence_over_legacy h]
  exact Nat.sub_le _ _

theorem supplied_takes_precedence (parameter : Option (Bool × Bool)) :
    valueAction true parameter = .supplied := rfl

theorem default_takes_precedence_over_vararg (isVararg : Bool) :
    valueAction false (some (true, isVararg)) = .useDefault := rfl

end ParserProofs.KlibCallArguments

end

section

namespace ParserProofs.KlibFinallyPlan

structure Step where
  stackIndex : Nat
  skipping : Nat
  outerHandlerIndex : Option Nat
  deriving DecidableEq

def outerHandlerIndex : Nat → Option Nat
  | 0 => none
  | index + 1 => some index

def plan (handlerDepths : List Nat) (destinationDepth : Nat) : List Step :=
  let stackDepth := handlerDepths.length
  ((handlerDepths.zipIdx.drop destinationDepth).reverse).map fun (handlerDepth, index) =>
    ⟨index, stackDepth - index, outerHandlerIndex handlerDepth⟩

theorem plan_length (handlerDepths : List Nat) (destinationDepth : Nat) :
    (plan handlerDepths destinationDepth).length = handlerDepths.length - destinationDepth := by
  simp [plan]

theorem plan_step_at (handlerDepths : List Nat) (destinationDepth offset : Nat)
    (h : offset < (plan handlerDepths destinationDepth).length) :
    let index := handlerDepths.length - 1 - offset
    (plan handlerDepths destinationDepth)[offset] =
      ⟨index, offset + 1, outerHandlerIndex (handlerDepths.getD index 0)⟩ := by
  have inRange : offset < handlerDepths.length - destinationDepth := by
    simpa [plan_length] using h
  have indexInRange : handlerDepths.length - 1 - offset < handlerDepths.length := by omega
  have indexEq :
      destinationDepth + (handlerDepths.length - destinationDepth - 1 - offset) =
        handlerDepths.length - 1 - offset := by omega
  simp only [plan, List.getElem_map, List.getElem_reverse, List.length_drop, List.length_zipIdx,
    List.getElem_drop, List.getElem_zipIdx, Nat.zero_add, indexEq, List.getD_eq_getElem?_getD, List.getD_getElem?, dite_eq_left indexInRange]
  congr 1
  omega

theorem outer_handler_index (depth index : Nat) :
    outerHandlerIndex depth = some index ↔ depth = index + 1 := by
  cases depth <;> simp [outerHandlerIndex]

theorem no_outer_handler (depth : Nat) :
    outerHandlerIndex depth = none ↔ depth = 0 := by
  cases depth <;> simp [outerHandlerIndex]

end ParserProofs.KlibFinallyPlan

end

section

namespace ParserProofs.KlibComponentSelection

def hasManifest (flags : UInt8) : Bool := flags &&& 1 != 0

def isEligibleDefault (flags : UInt8) : Bool :=
  hasManifest flags && (flags &&& 2 != 0)

def select (orderedFlags : Array UInt8) : Option Nat :=
  match orderedFlags.findIdx? isEligibleDefault with
  | some index => some index
  | none => orderedFlags.findIdx? hasManifest

theorem selectsEligibleDefault {orderedFlags : Array UInt8} {index : Nat}
    (h : orderedFlags.findIdx? isEligibleDefault = some index) :
    select orderedFlags = some index := by
  simp [select, h]

theorem selectsLeastManifestWithoutDefault {orderedFlags : Array UInt8} {index : Nat}
    (h : orderedFlags.findIdx? isEligibleDefault = none) :
    select orderedFlags = some index ↔
      ∃ bound : index < orderedFlags.size, hasManifest orderedFlags[index] ∧
        ∀ earlier (hlt : earlier < index),
          ¬hasManifest (orderedFlags[earlier]'(Nat.lt_trans hlt bound)) := by
  rw [select, h]
  exact Array.findIdx?_eq_some_iff_getElem

theorem rejectsWithoutManifest {orderedFlags : Array UInt8}
    (h : ∀ flags ∈ orderedFlags, hasManifest flags = false) :
    select orderedFlags = none := by
  have noDefault : orderedFlags.findIdx? isEligibleDefault = none :=
    Array.findIdx?_eq_none_iff.mpr fun flags member => by
      simp [isEligibleDefault, h flags member]
  rw [select, noDefault]
  exact Array.findIdx?_eq_none_iff.mpr h

end ParserProofs.KlibComponentSelection

end
