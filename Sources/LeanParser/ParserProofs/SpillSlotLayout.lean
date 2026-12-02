-- KUU-4855: coroutine spill slot layout. Each spilled expression is assigned
-- the slot equal to its position in the ordered spill list, so every target
-- is covered and slots are position-injective — distinct positions never
-- share a slot, which is what keeps spill and restore consistent for
-- different expressions across type shapes. Because a single map drives both
-- emission sites in the product code, spill and restore use the same slot
-- for a given expression by construction.

namespace ParserProofs

/-- Assign sequential slots starting at `start`. -/
def assignSlotsFrom {α : Type} : List α → Nat → List (α × Nat)
  | [], _ => []
  | x :: rest, start => (x, start) :: assignSlotsFrom rest (start + 1)

/-- The product layout: slots start at zero. -/
def assignSlots {α : Type} (xs : List α) : List (α × Nat) :=
  assignSlotsFrom xs 0

/-- Lookup the slot assigned to a target. -/
def lookupSpillSlot {α : Type} [BEq α] (target : α) : List (α × Nat) → Option Nat
  | [] => none
  | (x, slot) :: rest => if x == target then some slot else lookupSpillSlot target rest

/-- The slots are exactly `start, start + 1, …` in order — the specification
    of the layout. -/
theorem assignSlotsFrom_slots {α : Type} (xs : List α) (start : Nat) :
    (assignSlotsFrom xs start).map Prod.snd = List.range' start xs.length := by
  induction xs generalizing start with
  | nil => simp [assignSlotsFrom, List.range']
  | cons x rest ih =>
      simp only [assignSlotsFrom, List.map, List.length]
      have hrange : List.range' start (rest.length + 1)
          = start :: List.range' (start + 1) rest.length := rfl
      rw [hrange, ih (start + 1)]

/-- Elements of `range' s n` are at least `s`. -/
theorem mem_range'_ge (s n m : Nat) (h : m ∈ List.range' s n) : s ≤ m := by
  induction n generalizing s with
  | zero => cases h
  | succ k ih =>
      have h2 : m = s ∨ m ∈ List.range' (s + 1) k := List.mem_cons.mp h
      cases h2 with
      | inl heq => omega
      | inr hmem => have := ih (s + 1) hmem; omega

/-- Slots are pairwise distinct: no two positions share a slot, whatever the
    expressions are. -/
theorem slots_nodup {α : Type} (xs : List α) (start : Nat) :
    ((assignSlotsFrom xs start).map Prod.snd).Nodup := by
  rw [assignSlotsFrom_slots]
  have hnodup : ∀ s n, (List.range' s n).Nodup := by
    intro s n
    induction n generalizing s with
    | zero => simp [List.range']
    | succ k ih =>
        have hcons : List.range' s (k + 1) = s :: List.range' (s + 1) k := rfl
        rw [hcons, List.nodup_cons]
        exact ⟨fun hmem => by
          have := mem_range'_ge (s + 1) k s hmem
          omega, ih (s + 1)⟩
  exact hnodup start xs.length

/-- Coverage: every target in the input list is assigned a slot. -/
theorem all_targets_assigned {α : Type} [BEq α] [LawfulBEq α]
    (target : α) (xs : List α) (start : Nat) (h : target ∈ xs) :
    (lookupSpillSlot target (assignSlotsFrom xs start)).isSome := by
  induction xs generalizing start with
  | nil => cases h
  | cons x rest ih =>
      simp only [assignSlotsFrom, lookupSpillSlot]
      cases hbeq : (x == target) with
      | true => simp
      | false =>
          simp only [hbeq, Bool.false_eq_true, ↓reduceIte]
          have h2 : target = x ∨ target ∈ rest := List.mem_cons.mp h
          cases h2 with
          | inl heq =>
              subst heq
              simp [LawfulBEq.rfl] at hbeq
          | inr hmem =>
              exact ih (start + 1) hmem

/-- The head of the spill list gets exactly the starting slot. -/
theorem head_slot {α : Type} [BEq α] [LawfulBEq α]
    (x : α) (rest : List α) (start : Nat) :
    lookupSpillSlot x (assignSlotsFrom (x :: rest) start) = some start := by
  simp only [assignSlotsFrom, lookupSpillSlot]
  have hrfl : (x == x) = true := LawfulBEq.rfl
  simp [hrfl]

/-- Every assigned slot is at least the starting index, so slot zero belongs
    to the first spilled expression and restores never read a negative slot. -/
theorem lookupSpillSlot_ge_start {α : Type} [BEq α]
    (target : α) (xs : List α) (start n : Nat)
    (h : lookupSpillSlot target (assignSlotsFrom xs start) = some n) :
    start ≤ n := by
  induction xs generalizing start with
  | nil => simp [assignSlotsFrom, lookupSpillSlot] at h
  | cons x rest ih =>
      simp only [assignSlotsFrom, lookupSpillSlot] at h
      split at h
      · injection h with hn; omega
      · have := ih (start + 1) h
        omega

end ParserProofs
