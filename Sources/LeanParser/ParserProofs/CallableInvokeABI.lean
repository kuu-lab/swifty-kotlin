/-
Callable-value invoke ABI selection. The runtime dispatch ABI is keyed by the
source-level value arity: context receivers first, then the extension receiver,
then ordinary value parameters. The callable object itself is not part of this
arity; lowering prepends it separately.
-/

namespace ParserProofs.CallableInvokeABI

structure InvokeShape where
  contextReceiverCount : Nat
  valueParameterCount : Nat
  hasExtensionReceiver : Bool
  isSuspend : Bool
deriving Repr, DecidableEq

def valueArity (shape : InvokeShape) : Nat :=
  shape.contextReceiverCount + (if shape.hasExtensionReceiver then 1 else 0) + shape.valueParameterCount

inductive InvokeSelection where
  | fallback
  | regular (arity : Nat)
  | suspend (arity : Nat)
deriving Repr, DecidableEq

def selectInvokeABI (shape : InvokeShape) : InvokeSelection :=
  let arity := valueArity shape
  if shape.isSuspend then
    if arity ≤ 6 then .suspend arity else .fallback
  else
    if arity ≤ 22 then .regular arity else .fallback

theorem value_arity_counts_receivers_before_parameters :
    valueArity ⟨2, 3, true, false⟩ = 6 := by
  native_decide

theorem value_arity_ignores_the_callable_object :
    valueArity ⟨0, 0, false, false⟩ = 0 := by
  native_decide

theorem value_arity_matches_legacy_component_sum (shape : InvokeShape) :
    valueArity shape =
      shape.contextReceiverCount + shape.valueParameterCount +
        (if shape.hasExtensionReceiver then 1 else 0) := by
  cases receiver : shape.hasExtensionReceiver <;> simp [valueArity, receiver, Nat.add_assoc, Nat.add_comm, Nat.add_left_comm]

theorem regular_within_limit_selects_regular (shape : InvokeShape)
    (regular : shape.isSuspend = false) (withinLimit : valueArity shape ≤ 22) :
    selectInvokeABI shape = .regular (valueArity shape) := by
  simp [selectInvokeABI, regular, withinLimit]

theorem suspend_within_limit_selects_suspend (shape : InvokeShape)
    (suspend : shape.isSuspend = true) (withinLimit : valueArity shape ≤ 6) :
    selectInvokeABI shape = .suspend (valueArity shape) := by
  simp [selectInvokeABI, suspend, withinLimit]

theorem regular_selection_is_in_range {shape : InvokeShape} {arity : Nat}
    (selected : selectInvokeABI shape = .regular arity) :
    shape.isSuspend = false ∧ arity ≤ 22 := by
  unfold selectInvokeABI at selected
  by_cases suspend : shape.isSuspend = true
  · simp [suspend] at selected
    split at selected <;> contradiction
  · have isFalse : shape.isSuspend = false := Bool.eq_false_of_ne_true suspend
    simp [isFalse] at selected
    by_cases inRange : valueArity shape ≤ 22
    · simp [inRange] at selected
      cases selected
      exact ⟨isFalse, inRange⟩
    · simp [inRange] at selected

theorem suspend_selection_is_in_range {shape : InvokeShape} {arity : Nat}
    (selected : selectInvokeABI shape = .suspend arity) :
    shape.isSuspend = true ∧ arity ≤ 6 := by
  unfold selectInvokeABI at selected
  by_cases suspend : shape.isSuspend = true
  · simp [suspend] at selected
    by_cases inRange : valueArity shape ≤ 6
    · simp [inRange] at selected
      cases selected
      exact ⟨suspend, inRange⟩
    · simp [inRange] at selected
  · have isFalse : shape.isSuspend = false := Bool.eq_false_of_ne_true suspend
    simp [isFalse] at selected
    split at selected <;> contradiction

theorem regular_above_limit_falls_back (shape : InvokeShape)
    (regular : shape.isSuspend = false) (aboveLimit : ¬ valueArity shape ≤ 22) :
    selectInvokeABI shape = .fallback := by
  simp [selectInvokeABI, regular, aboveLimit]

theorem suspend_above_limit_falls_back (shape : InvokeShape)
    (suspend : shape.isSuspend = true) (aboveLimit : ¬ valueArity shape ≤ 6) :
    selectInvokeABI shape = .fallback := by
  simp [selectInvokeABI, suspend, aboveLimit]

theorem regular_boundary_is_selected :
    selectInvokeABI ⟨0, 22, false, false⟩ = .regular 22 := by
  native_decide

theorem regular_above_boundary_falls_back :
    selectInvokeABI ⟨0, 23, false, false⟩ = .fallback := by
  native_decide

theorem suspend_boundary_is_selected :
    selectInvokeABI ⟨0, 6, false, true⟩ = .suspend 6 := by
  native_decide

theorem suspend_above_boundary_falls_back :
    selectInvokeABI ⟨0, 7, false, true⟩ = .fallback := by
  native_decide

theorem mixed_context_extension_and_parameters_share_one_arity :
    selectInvokeABI ⟨2, 3, true, false⟩ = .regular 6 ∧
      selectInvokeABI ⟨2, 3, true, true⟩ = .suspend 6 := by
  native_decide

end ParserProofs.CallableInvokeABI
