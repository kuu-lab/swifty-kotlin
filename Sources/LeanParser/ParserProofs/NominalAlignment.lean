-- KUU-4899: nominal subtype alignment. Aligning a concrete class type to a
-- target constructor succeeds only along a valid inheritance path: identical
-- symbols align directly, reachable symbols through the lifted substitution,
-- and unreachable targets never align.

namespace ParserProofs

/-- The alignment decision for a nominal subtype/target pair. -/
inductive Alignment where
  /-- same class symbol: the type itself -/
  | direct
  /-- target reachable through inheritance: the lifted substitution -/
  | lifted
  /-- no valid path: alignment fails -/
  | reject

/-- The alignment decision mirroring `alignNominalSubtype`: nullability must
    be compatible first, then identity beats inheritance, and unreachable
    targets are rejected. -/
def alignNominal (nullabilityOk sameSymbol reachable : Bool) : Alignment :=
  if !nullabilityOk then .reject
  else if sameSymbol then .direct
  else if reachable then .lifted
  else .reject

/-- Unreachable types never align. -/
theorem unreachable_rejected (nullabilityOk sameSymbol : Bool) :
    alignNominal nullabilityOk sameSymbol false = .reject ∨ sameSymbol = true := by
  cases nullabilityOk <;> cases sameSymbol <;> simp [alignNominal]

/-- Incompatible nullability is always rejected, even for identical symbols. -/
theorem nullability_rejected (sameSymbol reachable : Bool) :
    alignNominal false sameSymbol reachable = .reject := rfl

/-- Identical symbols align directly without consulting reachability. -/
theorem same_symbol_direct (reachable : Bool) :
    alignNominal true true reachable = .direct := rfl

/-- Lifted alignment requires both reachability and distinct symbols. -/
theorem lifted_requires (nullabilityOk sameSymbol reachable : Bool)
    (h : alignNominal nullabilityOk sameSymbol reachable = .lifted) :
    nullabilityOk = true ∧ sameSymbol = false ∧ reachable = true := by
  cases nullabilityOk <;> cases sameSymbol <;> cases reachable <;> simp [alignNominal] at h ⊢

end ParserProofs
