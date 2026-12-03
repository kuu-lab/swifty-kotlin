-- KUU-4813: stability of a local variable's smart-cast facts across closure
-- writes. Each resolved write either executes in place (non-deferred), in
-- which case it cannot smuggle an incompatible value past the flow facts,
-- or is deferred — and a deferred write preserves the fact only when it has
-- a resolvable value capturing no outer local, of a non-error type that is a
-- subtype of the fact's type. The fact is preserved exactly when EVERY write
-- satisfies its condition.

namespace ParserProofs

/-- Per-write evidence assembled on the Swift side. -/
structure WriteEvidence where
  deferred : Bool
  hasValue : Bool
  capturesEmpty : Bool
  typeOk : Bool
  subtypeOk : Bool

/-- One write preserves the fact: non-deferred writes trivially do;
    deferred writes need the full chain. -/
def writePreserves (w : WriteEvidence) : Bool :=
  if !w.deferred then true
  else w.hasValue && w.capturesEmpty && w.typeOk && w.subtypeOk

/-- The stability decision over all resolved writes. -/
def closureWritesPreserve (writes : List WriteEvidence) : Bool :=
  writes.all writePreserves

/-- Only satisfied writes may be present: if the fact is preserved, every
    deferred write in the list carries the full evidence chain. -/
theorem preserved_implies_each_write (writes : List WriteEvidence)
    (h : closureWritesPreserve writes = true) :
    ∀ w ∈ writes, writePreserves w = true := by
  intro w hw
  unfold closureWritesPreserve at h
  rw [List.all_eq_true] at h
  exact h w hw

/-- A single failing write breaks preservation: the evidence must be
    unanimous. -/
theorem failing_write_breaks (writes : List WriteEvidence) (w : WriteEvidence)
    (hmem : w ∈ writes) (hfail : writePreserves w = false) :
    closureWritesPreserve writes = false := by
  unfold closureWritesPreserve
  cases h : writes.all writePreserves with
  | true =>
      rw [List.all_eq_true] at h
      have hp := h w hmem
      rw [hfail] at hp
      cases hp
  | false => rfl

/-- Non-deferred writes never break preservation on their own: any
    non-deferred write satisfies the per-write condition regardless of the
    remaining evidence. -/
theorem non_deferred_always_preserves (w : WriteEvidence)
    (h : w.deferred = false) : writePreserves w = true := by
  unfold writePreserves
  simp [h]

/-- The empty write set trivially preserves the fact. -/
theorem empty_writes_preserve : closureWritesPreserve [] = true := rfl

/-- A deferred write missing any chain link fails. -/
theorem deferred_needs_full_chain (w : WriteEvidence)
    (hdef : w.deferred = true)
    (h : w.hasValue = false ∨ w.capturesEmpty = false ∨ w.typeOk = false ∨ w.subtypeOk = false) :
    writePreserves w = false := by
  unfold writePreserves
  simp [hdef]
  rcases h with h1 | h2 | h3 | h4
  · simp [h1]
  · simp [h2]
  · simp [h3]
  · simp [h4]

end ParserProofs
