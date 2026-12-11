namespace ParserProofs.WasmStaticDataLayout

def dataOffsetLimit : Nat := 2^31 - 1
def pageSize : Nat := 65536
def maxMemoryPages : Nat := 65536
def initialHeapPages : Nat := 16
def heapAlignment : Nat := 16

-- The last aligned address for which the legacy initial page count fits wasm32.
def heapBaseLimit : Nat :=
  (maxMemoryPages - initialHeapPages + 1) * pageSize - heapAlignment

structure Placement where
  offset : Nat
  nextCursor : Nat
  deriving DecidableEq

structure HeapLayout where
  base : Nat
  pages : Nat
  deriving DecidableEq

def place (cursor length : Nat) : Option Placement :=
  if cursor ≤ dataOffsetLimit ∧ cursor + length ≤ heapBaseLimit then
    some ⟨cursor, cursor + length⟩
  else none

def alignHeap (cursor : Nat) : Nat :=
  (cursor + (heapAlignment - 1)) / heapAlignment * heapAlignment

def initialPages (base : Nat) : Nat :=
  base / pageSize + initialHeapPages

def finish (cursor : Nat) : Option HeapLayout :=
  if cursor ≤ heapBaseLimit then
    let base := alignHeap cursor
    some ⟨base, initialPages base⟩
  else none

theorem place_spec (cursor length : Nat) (plan : Placement) :
    place cursor length = some plan ↔
      plan.offset = cursor ∧ plan.nextCursor = plan.offset + length ∧
      plan.offset ≤ dataOffsetLimit ∧ plan.nextCursor ≤ heapBaseLimit := by
  unfold place
  split
  · rename_i fits
    constructor
    · intro h
      cases h
      exact ⟨rfl, rfl, fits.1, fits.2⟩
    · rintro ⟨hOffset, hEnd, _, _⟩
      cases plan
      simp_all
  · rename_i tooLarge
    simp only [reduceCtorEq, false_iff]
    rintro ⟨offset, next, offsetFits, endFits⟩
    rw [offset] at offsetFits
    rw [next, offset] at endFits
    exact tooLarge ⟨offsetFits, endFits⟩

theorem place_rejects_iff (cursor length : Nat) :
    place cursor length = none ↔
      dataOffsetLimit < cursor ∨ heapBaseLimit < cursor + length := by
  simp [place]
  omega

theorem consecutive_segments_disjoint {cursor firstLength secondLength : Nat}
    {first second : Placement}
    (hFirst : place cursor firstLength = some first)
    (hSecond : place first.nextCursor secondLength = some second) :
    cursor ≤ first.offset ∧ first.offset ≤ first.nextCursor ∧
      first.nextCursor ≤ second.offset ∧ second.offset ≤ second.nextCursor := by
  obtain ⟨_, _, _, _⟩ := (place_spec _ _ _).mp hFirst
  obtain ⟨_, _, _, _⟩ := (place_spec _ _ _).mp hSecond
  omega

theorem alignHeap_spec (cursor : Nat) :
    cursor ≤ alignHeap cursor ∧ alignHeap cursor % heapAlignment = 0 ∧
      alignHeap cursor < cursor + heapAlignment := by
  unfold alignHeap heapAlignment
  omega

theorem finish_spec {cursor : Nat} {plan : HeapLayout}
    (h : finish cursor = some plan) :
    cursor ≤ plan.base ∧ plan.base % heapAlignment = 0 ∧
      plan.base < cursor + heapAlignment ∧
      plan.base ≤ heapBaseLimit ∧ plan.pages = initialPages plan.base ∧
      plan.pages ≤ maxMemoryPages ∧ plan.base < plan.pages * pageSize := by
  unfold finish at h
  split at h
  · rename_i fits
    cases h
    obtain ⟨ordered, aligned, nearest⟩ := alignHeap_spec cursor
    refine ⟨ordered, aligned, nearest, ?_, rfl, ?_, ?_⟩ <;>
      simp only [heapBaseLimit, initialPages, heapAlignment, maxMemoryPages, pageSize,
        initialHeapPages] at * <;> omega
  · contradiction

theorem finish_rejects_iff (cursor : Nat) :
    finish cursor = none ↔ maxMemoryPages < initialPages (alignHeap cursor) := by
  unfold finish initialPages alignHeap heapBaseLimit maxMemoryPages initialHeapPages
    pageSize heapAlignment
  have h : (cursor + (16 - 1)) / 16 * 16 / 65536 = (cursor + 15) / 65536 := by
    rw [show (16 - 1 : Nat) = 15 by rfl, Nat.mul_comm,
      show (65536 : Nat) = 16 * 4096 by rfl,
      Nat.mul_div_mul_left _ _ (by decide), Nat.div_div_eq_div_mul]
  rw [h]
  split <;> simp <;> omega

theorem placement_fits_words {cursor length : Nat} {plan : Placement}
    (h : place cursor length = some plan) :
    plan.offset < 2^31 ∧ plan.nextCursor < 2^32 - 1 := by
  obtain ⟨_, _, _, _⟩ := (place_spec _ _ _).mp h
  simp only [dataOffsetLimit, heapBaseLimit, maxMemoryPages, initialHeapPages,
    pageSize, heapAlignment] at *
  omega

theorem heap_layout_fits_words {cursor : Nat} {plan : HeapLayout}
    (h : finish cursor = some plan) :
    plan.base < 2^32 ∧ plan.pages < 2^32 - 1 := by
  obtain ⟨_, _, _, _, _, _, _⟩ := finish_spec h
  simp only [heapBaseLimit, maxMemoryPages, initialHeapPages, pageSize, heapAlignment] at *
  omega

end ParserProofs.WasmStaticDataLayout
