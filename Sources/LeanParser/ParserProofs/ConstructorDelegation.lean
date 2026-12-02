namespace ParserProofs.ConstructorDelegation

inductive DelegationKind where
  | omitted
  | thisCall
  | superCall
  deriving DecidableEq

inductive DelegationDiagnostic where
  | none
  | missingSuperclass
  | delegationCycle
  deriving DecidableEq

def hasDelegationCycle (hasPrimarySyntax : Bool) (kinds : List DelegationKind) : Bool :=
  !hasPrimarySyntax && !kinds.isEmpty && kinds.all (fun kind => decide (kind = .thisCall))

def diagnosticFor (hasSuperclass hasCycle : Bool) : DelegationKind → DelegationDiagnostic
  | .omitted => .none
  | .thisCall => if hasCycle then .delegationCycle else .none
  | .superCall => if hasSuperclass then .none else .missingSuperclass

def diagnosticPlan (hasPrimarySyntax hasSuperclass : Bool) (kinds : List DelegationKind) :
    List DelegationDiagnostic :=
  kinds.map (diagnosticFor hasSuperclass (hasDelegationCycle hasPrimarySyntax kinds))

theorem hasDelegationCycle_iff (hasPrimarySyntax : Bool) (kinds : List DelegationKind) :
    hasDelegationCycle hasPrimarySyntax kinds = true ↔
      hasPrimarySyntax = false ∧ kinds ≠ [] ∧ ∀ kind ∈ kinds, kind = .thisCall := by
  simp [hasDelegationCycle, List.all_eq_true, and_assoc]

theorem diagnosticPlan_length (hasPrimarySyntax hasSuperclass : Bool)
    (kinds : List DelegationKind) :
    (diagnosticPlan hasPrimarySyntax hasSuperclass kinds).length = kinds.length := by
  simp [diagnosticPlan]

private theorem missingSuperclass_iff (hasSuperclass hasCycle : Bool) (kind : DelegationKind) :
    diagnosticFor hasSuperclass hasCycle kind = .missingSuperclass ↔
      hasSuperclass = false ∧ kind = .superCall := by
  cases hasSuperclass <;> cases hasCycle <;> cases kind <;> simp [diagnosticFor]

private theorem delegationCycle_iff (hasSuperclass hasCycle : Bool) (kind : DelegationKind) :
    diagnosticFor hasSuperclass hasCycle kind = .delegationCycle ↔
      hasCycle = true ∧ kind = .thisCall := by
  cases hasSuperclass <;> cases hasCycle <;> cases kind <;> simp [diagnosticFor]

theorem missingSuperclass_at_iff (hasPrimarySyntax hasSuperclass : Bool)
    (kinds : List DelegationKind) (index : Nat) (h : index < kinds.length) :
    (diagnosticPlan hasPrimarySyntax hasSuperclass kinds)[index]'(by simpa [diagnosticPlan] using h)
      = .missingSuperclass ↔ hasSuperclass = false ∧ kinds[index] = .superCall := by
  simp only [diagnosticPlan, List.getElem_map, missingSuperclass_iff]

theorem delegationCycle_at_iff (hasPrimarySyntax hasSuperclass : Bool)
    (kinds : List DelegationKind) (index : Nat) (h : index < kinds.length) :
    (diagnosticPlan hasPrimarySyntax hasSuperclass kinds)[index]'(by simpa [diagnosticPlan] using h)
      = .delegationCycle ↔
        hasPrimarySyntax = false ∧ kinds ≠ [] ∧ ∀ kind ∈ kinds, kind = .thisCall := by
  rw [← hasDelegationCycle_iff]
  simp only [diagnosticPlan, List.getElem_map, delegationCycle_iff]
  exact ⟨And.left, fun hc => ⟨hc, ((hasDelegationCycle_iff _ _).mp hc).2.2 _ (List.getElem_mem h)⟩⟩

end ParserProofs.ConstructorDelegation
