-- KUU-4923: JVM exception table protection ranges and handler priority.
-- Decides, per handler, whether it becomes an exception-table entry, is
-- dropped as an empty range, or makes the table unresolvable.

namespace ParserProofs

structure ExceptionHandlerInput where
  startPc : Option Nat
  endPc : Option Nat
  handlerPc : Option Nat
  typeIndex : Nat

structure ExceptionTableEntry where
  startPc : Nat
  endPc : Nat
  handlerPc : Nat
  typeIndex : Nat

/-- A handler is unresolvable when any label is missing or its range is inverted. -/
def errored (h : ExceptionHandlerInput) : Bool :=
  match h.startPc, h.endPc, h.handlerPc with
  | some s, some e, some _ => decide (e < s)
  | _, _, _ => true

/-- The entry a handler contributes, if any. Empty ranges contribute nothing. -/
def keepOf (h : ExceptionHandlerInput) : Option ExceptionTableEntry :=
  match h.startPc, h.endPc, h.handlerPc with
  | some s, some e, some hp =>
    if s < e then some ⟨s, e, hp, h.typeIndex⟩ else none
  | _, _, _ => none

/-- The exception table plan: unresolvable when any handler errors, otherwise
    the kept entries in input order, which is the JVM catch-matching priority. -/
def planTable (handlers : List ExceptionHandlerInput) : Option (List ExceptionTableEntry) :=
  if handlers.any errored then none
  else some (handlers.filterMap keepOf)

theorem keepOf_some_range_nonempty (h : ExceptionHandlerInput) (entry : ExceptionTableEntry)
    (hkeep : keepOf h = some entry) : entry.startPc < entry.endPc := by
  simp only [keepOf] at hkeep
  split at hkeep
  · split at hkeep
    · next hlt =>
      simp only [Option.some.injEq] at hkeep
      subst hkeep
      exact hlt
    · simp at hkeep
  · simp at hkeep

theorem planTable_entries_have_nonempty_ranges (handlers : List ExceptionHandlerInput)
    (out : List ExceptionTableEntry) (hplan : planTable handlers = some out)
    (entry : ExceptionTableEntry) (hmem : entry ∈ out) : entry.startPc < entry.endPc := by
  simp only [planTable] at hplan
  split at hplan
  · simp at hplan
  · simp only [Option.some.injEq] at hplan
    subst hplan
    rw [List.mem_filterMap] at hmem
    obtain ⟨h, _, hkeep⟩ := hmem
    exact keepOf_some_range_nonempty h entry hkeep

/-- Kept entries appear in input order, preserving the JVM handler priority. -/
theorem planTable_entries_in_input_order (handlers : List ExceptionHandlerInput)
    (out : List ExceptionTableEntry) (hplan : planTable handlers = some out) :
    out = handlers.filterMap keepOf := by
  simp only [planTable] at hplan
  split at hplan
  · simp at hplan
  · exact (Option.some.inj hplan).symm

/-- The table is unresolvable exactly when some handler is unresolvable. -/
theorem planTable_none_iff_exists_errored (handlers : List ExceptionHandlerInput) :
    planTable handlers = none ↔ handlers.any errored = true := by
  unfold planTable
  split <;> rename_i h
  · constructor
    · intro
      exact h
    · intro
      rfl
  · constructor
    · intro hc
      simp at hc
    · intro hh
      exact absurd hh h

/-- A fully resolved empty range is dropped, not an error. -/
theorem empty_range_is_dropped (s : Nat) (hp : Nat) (t : Nat) :
    keepOf ⟨some s, some s, some hp, t⟩ = none ∧ errored ⟨some s, some s, some hp, t⟩ = false := by
  constructor
  · simp [keepOf]
  · simp [errored]

end ParserProofs
