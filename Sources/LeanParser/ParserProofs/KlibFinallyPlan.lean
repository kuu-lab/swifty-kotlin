import Std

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
    List.getElem_drop, List.getElem_zipIdx, Nat.zero_add, indexEq, List.getD_eq_getElem?_getD, List.getD_getElem?, dif_pos indexInRange, Option.getD_some]
  congr 1
  omega

theorem outer_handler_index (depth index : Nat) :
    outerHandlerIndex depth = some index ↔ depth = index + 1 := by
  cases depth <;> simp [outerHandlerIndex]

theorem no_outer_handler (depth : Nat) :
    outerHandlerIndex depth = none ↔ depth = 0 := by
  cases depth <;> simp [outerHandlerIndex]

end ParserProofs.KlibFinallyPlan
