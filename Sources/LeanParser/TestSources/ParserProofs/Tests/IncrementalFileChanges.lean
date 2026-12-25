import ParserProofs.Runtime.IncrementalCachePlanningRuntime

namespace ParserProofs.Tests.IncrementalFileChanges

open ParserProofs.Runtime.IncrementalFileChanges

example (current previous : UInt64) :
    hasChanged true current previous = false ↔
      current ≠ 0 ∧ previous ≠ 0 ∧ current = previous := by
  simp [hasChanged, bne, Bool.or_eq_false_iff, beq_eq_false_iff_ne, and_assoc]

example (current previous : UInt64) :
    hasChanged false current previous = true ↔ previous ≠ 0 := by
  simp [hasChanged, bne, beq_eq_false_iff_ne]

example : (run ⟨#[]⟩).positions = #[] := by decide +kernel

example : (run ⟨#[1, 1, 1, 1, 0, 2, 0, 2, 2, 1, 2, 0, 1, 2, 3, 0, 1, 0]⟩).positions =
    #[1, 2, 3, 4] := by decide +kernel

end ParserProofs.Tests.IncrementalFileChanges
