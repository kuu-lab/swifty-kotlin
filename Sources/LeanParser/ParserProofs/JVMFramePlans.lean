section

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

end

section

-- KUU-4921: upper bound for the JVM operand stack a call sequence needs.
-- Each call site requires `base` slots (receiver or fixed overhead) plus the
-- widths of its arguments; the method's max_stack is the running maximum over
-- all sites, starting from the emitter's initial floor.

namespace ParserProofs

/-- The operand-stack requirement of one call site. -/
def siteRequirement (base : Nat) (widths : List Nat) : Nat :=
  base + widths.sum

/-- The running maximum after one site. -/
def updateMax (current requirement : Nat) : Nat :=
  max current requirement

/-- The final max_stack for a sequence of sites, each a base and its argument
    widths, starting from the emitter's floor. -/
def finalMax (floor : Nat) (sites : List (Nat × List Nat)) : Nat :=
  sites.foldl (fun acc site => updateMax acc (siteRequirement site.1 site.2)) floor

theorem siteRequirement_covers_base (base : Nat) (widths : List Nat) :
    base ≤ siteRequirement base widths := by
  simp [siteRequirement]

theorem siteRequirement_covers_each_width (base : Nat) (widths : List Nat) :
    ∀ w ∈ widths, w ≤ siteRequirement base widths := by
  intro w hw
  simp only [siteRequirement]
  have h : w ≤ widths.sum := by
    induction widths with
    | nil => simp at hw
    | cons x xs ih =>
      simp only [List.sum_cons]
      rw [List.mem_cons] at hw
      cases hw with
      | inl heq => rw [heq]; omega
      | inr hmem => have h2 := ih hmem; omega
  omega

theorem updateMax_covers (current requirement : Nat) :
    current ≤ updateMax current requirement ∧ requirement ≤ updateMax current requirement :=
  ⟨Nat.le_max_left _ _, Nat.le_max_right _ _⟩

theorem foldl_max_ge_floor : ∀ (sites : List (Nat × List Nat)) (floor : Nat),
    floor ≤ finalMax floor sites := by
  intro sites
  induction sites with
  | nil => intro floor; simp [finalMax]
  | cons site rest ih =>
    intro floor
    simp only [finalMax, List.foldl_cons]
    have h1 : floor ≤ updateMax floor (siteRequirement site.1 site.2) := (updateMax_covers _ _).1
    have h2 := ih (updateMax floor (siteRequirement site.1 site.2))
    exact Nat.le_trans h1 h2

theorem foldl_max_ge_site_requirement : ∀ (sites : List (Nat × List Nat)) (floor : Nat),
    ∀ site ∈ sites, siteRequirement site.1 site.2 ≤ finalMax floor sites := by
  intro sites
  induction sites with
  | nil => intro floor site hmem; simp at hmem
  | cons head rest ih =>
    intro floor site hmem
    simp only [finalMax, List.foldl_cons]
    simp only [List.mem_cons] at hmem
    have hhead : siteRequirement head.1 head.2 ≤ updateMax floor (siteRequirement head.1 head.2) :=
      (updateMax_covers _ _).2
    have hrest : ∀ s ∈ rest, siteRequirement s.1 s.2 ≤ finalMax (updateMax floor (siteRequirement head.1 head.2)) rest :=
      ih (updateMax floor (siteRequirement head.1 head.2))
    simp only [finalMax] at hrest ⊢
    cases hmem with
    | inl heq =>
      rw [heq]
      have hfloor : updateMax floor (siteRequirement head.1 head.2) ≤
          finalMax (updateMax floor (siteRequirement head.1 head.2)) rest :=
        foldl_max_ge_floor rest _
      exact Nat.le_trans hhead hfloor
    | inr hmem =>
      exact hrest site hmem

end ParserProofs

end

section

namespace ParserProofs

inductive VerificationTag where
  | top
  | uninitializedThis
  | uninitializedAt (offset : Nat)
  | intTag
  | floatTag
  | doubleTag
  | longTag
  | objectTag
  deriving DecidableEq, Repr

inductive StackTypeKind where
  | intLike
  | floatLike
  | doubleLike
  | longLike
  | referenceLike
  deriving DecidableEq, Repr

def verificationTag (isHandlerSlot : Bool) (uninitialized : Option Nat) (isThis : Bool) (kind : StackTypeKind) : VerificationTag :=
  if isHandlerSlot then .top
  else match uninitialized with
    | some offset => if isThis then .uninitializedThis else .uninitializedAt offset
    | none =>
      match kind with
      | .intLike => .intTag
      | .floatLike => .floatTag
      | .doubleLike => .doubleTag
      | .longLike => .longTag
      | .referenceLike => .objectTag

theorem uninitialized_never_typed (isHandlerSlot : Bool) (offset : Nat) (isThis : Bool) (kind : StackTypeKind) :
    verificationTag isHandlerSlot (some offset) isThis kind = .top
    ∨ verificationTag isHandlerSlot (some offset) isThis kind = .uninitializedThis
    ∨ ∃ off, verificationTag isHandlerSlot (some offset) isThis kind = .uninitializedAt off := by
  unfold verificationTag
  cases isHandlerSlot <;> cases isThis <;> simp

theorem handler_slot_is_top (uninitialized : Option Nat) (isThis : Bool) (kind : StackTypeKind) :
    verificationTag true uninitialized isThis kind = .top := by
  unfold verificationTag
  rfl

end ParserProofs

end
