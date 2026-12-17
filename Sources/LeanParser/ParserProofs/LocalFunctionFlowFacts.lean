namespace ParserProofs.LocalFunctionFlowFacts

inductive Root where
  | mutableLocal (stableReceiver : Bool)
  | immutableLocal (delegated : Bool)
  | property (stableTopLevel : Bool)
  | receiver
  | unsupported

def Root.isStable : Root → Bool
  | .mutableLocal stableReceiver => stableReceiver
  | .immutableLocal delegated => !delegated
  | .property stableTopLevel => stableTopLevel
  | .receiver => true
  | .unsupported => false

def inherits (factStable : Bool) (root : Root) (properties : List Bool) : Bool :=
  factStable && root.isStable && properties.all id

theorem inherits_iff {factStable : Bool} {root : Root} {properties : List Bool} :
    inherits factStable root properties = true ↔
      factStable = true ∧ root.isStable = true ∧ ∀ stable ∈ properties, stable = true := by
  simp [inherits, Bool.and_eq_true, List.all_eq_true, and_assoc]

end ParserProofs.LocalFunctionFlowFacts
