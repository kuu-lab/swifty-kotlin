namespace ParserProofs.JVMConstantPool

def maxSlots : Nat := 65534

def slotWidth (tag : UInt8) : Nat :=
  if tag == 5 || tag == 6 then 2 else 1

inductive Placement where
  | reuse (index : Nat)
  | insert (index slots : Nat)
  | full
  deriving DecidableEq

/-- `existing` is the lookup result for the serialized key, including its tag.
The caller indexes only entries with bytes, so reserved slots cannot be hits. -/
def place (occupied : Nat) (existing : Option Nat) (tag : UInt8) : Placement :=
  match existing with
  | some index => .reuse index
  | none =>
    let slots := slotWidth tag
    if occupied + slots ≤ maxSlots then .insert (occupied + 1) slots else .full

theorem reuse_keeps_index (occupied index : Nat) (tag : UInt8) :
    place occupied (some index) tag = .reuse index := rfl

theorem insert_at_frontier {occupied index slots : Nat} {existing : Option Nat} {tag : UInt8}
    (decision : place occupied existing tag = .insert index slots) :
    index = occupied + 1 ∧ slots = slotWidth tag ∧ occupied + slots + 1 ≤ 65535 := by
  cases existing with
  | some existing => simp [place] at decision
  | none =>
    simp only [place] at decision
    split at decision
    · rename_i fits
      cases decision
      unfold maxSlots at fits
      exact ⟨rfl, rfl, by omega⟩
    · contradiction

theorem fresh_overflow (occupied : Nat) (tag : UInt8) :
    place occupied none tag = .full ↔ maxSlots < occupied + slotWidth tag := by
  by_cases fits : occupied + slotWidth tag ≤ maxSlots
  · simp [place, fits, Nat.not_lt.mpr fits]
  · simp [place, fits, Nat.lt_of_not_ge fits]

theorem wide_reserves_following_slot {occupied index slots : Nat} {existing : Option Nat}
    {tag : UInt8} (wide : tag = 5 ∨ tag = 6)
    (decision : place occupied existing tag = .insert index slots) :
    index + 1 = occupied + slots := by
  obtain ⟨rfl, rfl, _⟩ := insert_at_frontier decision
  rcases wide with rfl | rfl <;> simp [slotWidth]

theorem reserved_slot_cannot_be_selected (occupied reserved : Nat) (existing : Option Nat)
    (tag : UInt8) (withinPool : reserved ≤ occupied) (notIndexed : existing ≠ some reserved) :
    place occupied existing tag ≠ .reuse reserved ∧
    ∀ slots, place occupied existing tag ≠ .insert reserved slots := by
  cases existing with
  | some index => simpa [place] using notIndexed
  | none =>
    simp only [place]
    split
    · have beyondReserved : occupied + 1 ≠ reserved := by omega
      simp [beyondReserved]
    · simp

end ParserProofs.JVMConstantPool
