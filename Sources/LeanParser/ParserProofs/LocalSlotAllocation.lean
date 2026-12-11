-- KUU-4922: JVM local slot allocation and max_locals.
-- A sequence of value widths (1 or 2 slots) is bump-allocated from zero;
-- allocation fails when the next slot would exceed the JVM limit of 65535.

namespace ParserProofs

def jvmSlotLimit : Nat := 65535

/-- One allocation step: the value occupies [nextSlot, nextSlot + width). -/
def allocateStep (nextSlot width : Nat) : Option (Nat × Nat) :=
  if width == 0 then none
  else if nextSlot + width > jvmSlotLimit then none
  else some (nextSlot, nextSlot + width)

/-- The raw bump allocation: value i starts at the running total of the
    previous widths, so interval i ends exactly where interval i+1 begins
    and no two regions overlap. -/
def allocSlots : List Nat → Nat → List Nat × Nat
  | [], next => ([], next)
  | w :: rest, next =>
    let (slots, total) := allocSlots rest (next + w)
    (next :: slots, total)

/-- Allocation succeeds when every width is positive and the final total
    stays within the JVM limit; since widths are positive the running
    totals increase, so the final check covers every intermediate step. -/
def allocationSucceeds (widths : List Nat) (start : Nat) : Bool :=
  widths.all (fun w => w != 0) && decide (start + widths.sum ≤ jvmSlotLimit)

def allocateAll (widths : List Nat) (start : Nat) : Option (List Nat × Nat) :=
  if allocationSucceeds widths start then some (allocSlots widths start) else none

/-- The intervals are valid when value i starts exactly at the running total
    of all previous widths: slot i = start + width 0 + ... + width (i-1).
    Since each width is positive, interval i ends where interval i+1 begins,
    so no two allocated regions overlap. -/
def intervalsValid : List (Nat × Nat) → Nat → Prop
  | [], _ => True
  | (w, s) :: rest, next => s = next ∧ intervalsValid rest (next + w)

theorem allocSlots_valid : ∀ (widths : List Nat) (start : Nat),
    intervalsValid (widths.zip (allocSlots widths start).1) start := by
  intro widths
  induction widths with
  | nil => intro start; exact True.intro
  | cons w rest ih =>
    intro start
    show intervalsValid ((w, start) :: rest.zip (allocSlots rest (start + w)).1) start
    exact ⟨rfl, ih (start + w)⟩

/-- max_locals is exactly the sum of all widths past the start, so it covers
    every allocated slot. -/
theorem allocSlots_total_is_sum : ∀ (widths : List Nat) (start : Nat),
    (allocSlots widths start).2 = start + widths.sum := by
  intro widths
  induction widths with
  | nil => intro start; rfl
  | cons w rest ih =>
    intro start
    simp only [allocSlots, List.sum_cons]
    have h := ih (start + w)
    omega

theorem allocateStep_within_limit (nextSlot width slot next' : Nat)
    (h : allocateStep nextSlot width = some (slot, next')) :
    slot = nextSlot ∧ next' = nextSlot + width ∧ slot + width ≤ jvmSlotLimit := by
  simp only [allocateStep] at h
  split at h
  · simp at h
  · split at h
    · simp at h
    · next hne hlt =>
      simp only [Option.some.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      simp at hlt
      exact ⟨rfl, rfl, by omega⟩

/-- The step function agrees with the batch allocation on success. -/
theorem allocateAll_step_cons (widths : List Nat) (start w : Nat)
    (hsuccess : allocationSucceeds (w :: widths) start = true) :
    allocateStep start w = some (start, start + w) := by
  simp only [allocationSucceeds, List.all_cons, List.sum_cons, Bool.and_eq_true] at hsuccess
  obtain ⟨⟨hw, _⟩, hlimit⟩ := hsuccess
  have hle : start + (w + widths.sum) ≤ jvmSlotLimit := of_decide_eq_true hlimit
  simp only [allocateStep]
  split
  · next hz =>
    rw [beq_iff_eq] at hz
    subst hz
    simp at hw
  · split
    · next ho =>
      simp at ho
      omega
    · rfl

end ParserProofs
