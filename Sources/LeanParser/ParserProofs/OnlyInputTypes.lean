set_option warningAsError true

namespace ParserProofs.OnlyInputTypes

inductive Operand where
  | type (id : UInt32)
  | variable (id : UInt32)

def mentions (variableId inferredId : UInt32) : Operand × Operand → Bool
  | (.type ty, .variable v) | (.variable v, .type ty) => v == variableId && ty == inferredId
  | _ => false

def satisfies (required : List (UInt32 × UInt32)) (constraints : List (Operand × Operand)) : Bool :=
  required.all fun (variableId, inferredId) => constraints.any (mentions variableId inferredId)

theorem mentions_swap (variableId inferredId : UInt32) (left right : Operand) :
    mentions variableId inferredId (left, right) = mentions variableId inferredId (right, left) := by
  cases left <;> cases right <;> rfl

theorem satisfies_iff (required : List (UInt32 × UInt32)) (constraints : List (Operand × Operand)) :
    satisfies required constraints = true ↔
      ∀ pair ∈ required,
        (Operand.variable pair.1, Operand.type pair.2) ∈ constraints ∨
        (Operand.type pair.2, Operand.variable pair.1) ∈ constraints := by
  simp only [satisfies, List.all_eq_true, List.any_eq_true]
  constructor
  · intro accepted pair present
    obtain ⟨⟨left, right⟩, member, matched⟩ := accepted pair present
    cases left <;> cases right <;> simp_all [mentions]
  · intro witnessed pair present
    rcases witnessed pair present with forward | backward
    · exact ⟨_, forward, by simp [mentions]⟩
    · exact ⟨_, backward, by simp [mentions]⟩

end ParserProofs.OnlyInputTypes
