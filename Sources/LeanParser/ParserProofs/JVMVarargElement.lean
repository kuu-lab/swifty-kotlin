set_option warningAsError true

namespace ParserProofs.JVMVarargElement

inductive SubstitutionState where
  | unknown
  | unchanged
  | changed
  deriving Repr, DecidableEq

inductive ElementAction where
  | erased
  | specialized
  | needsSubstitution
  deriving Repr, DecidableEq

inductive ArrayRepresentation where
  | primitive
  | reference
  deriving Repr, DecidableEq

structure SelectionFacts where
  hasBinding : Bool
  hasSignature : Bool
  varargIndexInBounds : Bool
  isVararg : Bool
  parameterTypeInBounds : Bool
  deriving Repr, DecidableEq

/-- The call-site facts required before generic substitution may control the
physical vararg component. -/
def factsComplete (facts : SelectionFacts) : Bool :=
  facts.hasBinding && facts.hasSignature && facts.varargIndexInBounds &&
    facts.isVararg && facts.parameterTypeInBounds

/-- Substitution is requested only after the signature facts are complete.
Once supplied, a changed substitution selects the specialized component while
an unchanged substitution keeps the erased component. -/
def selectAction (facts : SelectionFacts) (substitution : SubstitutionState) : ElementAction :=
  if factsComplete facts then
    match substitution with
    | .unknown => .needsSubstitution
    | .unchanged => .erased
    | .changed => .specialized
  else
    .erased

/-- Reference arrays can be retyped with `Arrays.copyOf`. Primitive spread
arrays already carry their exact physical component representation. -/
def spreadNeedsCopy (spread : Bool) (representation : ArrayRepresentation) : Bool :=
  spread &&
    match representation with
    | .primitive => false
    | .reference => true

theorem specialized_iff_complete_and_changed (facts : SelectionFacts) (substitution : SubstitutionState) :
    selectAction facts substitution = .specialized ↔
      factsComplete facts = true ∧ substitution = .changed := by
  by_cases complete : factsComplete facts = true
  · cases substitution <;> simp [selectAction, complete]
  · cases substitution <;> simp [selectAction, complete]

theorem needsSubstitution_iff_complete_and_unknown (facts : SelectionFacts) (substitution : SubstitutionState) :
    selectAction facts substitution = .needsSubstitution ↔
      factsComplete facts = true ∧ substitution = .unknown := by
  by_cases complete : factsComplete facts = true
  · cases substitution <;> simp [selectAction, complete]
  · cases substitution <;> simp [selectAction, complete]

theorem incomplete_facts_select_erased (facts : SelectionFacts) (substitution : SubstitutionState)
    (incomplete : factsComplete facts = false) :
    selectAction facts substitution = .erased := by
  simp [selectAction, incomplete]

theorem unchanged_substitution_selects_erased (facts : SelectionFacts) :
    selectAction facts .unchanged = .erased := by
  by_cases complete : factsComplete facts = true <;> simp [selectAction, complete]

theorem known_substitution_never_needs_substitution (facts : SelectionFacts) (substitution : SubstitutionState)
    (known : substitution ≠ .unknown) :
    selectAction facts substitution ≠ .needsSubstitution := by
  cases substitution <;> by_cases complete : factsComplete facts = true <;> simp [selectAction, complete] at known ⊢

theorem spread_copy_iff_spread_reference_array
    (spread : Bool) (representation : ArrayRepresentation) :
    spreadNeedsCopy spread representation = true ↔
      spread = true ∧ representation = .reference := by
  cases spread <;> cases representation <;> simp [spreadNeedsCopy]

theorem primitive_spread_array_is_not_copied :
    spreadNeedsCopy true .primitive = false := rfl

theorem non_spread_input_is_not_copied (representation : ArrayRepresentation) :
    spreadNeedsCopy false representation = false := by
  cases representation <;> rfl

end ParserProofs.JVMVarargElement
