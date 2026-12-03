namespace ParserProofs.DeclarationInvalidation

structure DIUnit where
  present : Bool
  signatureHash : Nat
  bodyHash : Nat
  references : List Nat

def diAbsent : DIUnit := { present := false, signatureHash := 0, bodyHash := 0, references := [] }

private def diUnitAt (units : Array DIUnit) (id : Nat) : DIUnit :=
  (units[id]?).getD diAbsent

private def diDepends (units : Array DIUnit) (dependent reference : Nat) : Bool :=
  let unit := diUnitAt units dependent
  unit.present && reference ∈ unit.references

private def diSignatureChanged (current previous : Array DIUnit) (id : Nat) : Bool :=
  let newUnit := diUnitAt current id
  let oldUnit := diUnitAt previous id
  newUnit.present && oldUnit.present && newUnit.signatureHash != oldUnit.signatureHash

private def diSelfInvalidated (current previous : Array DIUnit) (id : Nat) : Bool :=
  let newUnit := diUnitAt current id
  let oldUnit := diUnitAt previous id
  newUnit.present &&
    (!oldUnit.present ||
      newUnit.bodyHash != oldUnit.bodyHash ||
      newUnit.references != oldUnit.references ||
      newUnit.signatureHash != oldUnit.signatureHash)

private def diDependentOfSignatureChange (current previous : Array DIUnit) (id : Nat) : Bool :=
  (List.range current.size).any fun target =>
    diSignatureChanged current previous target &&
      (diDepends current id target || diDepends previous id target)

private def diDependentOfDeletion (current previous : Array DIUnit) (id : Nat) : Bool :=
  (List.range previous.size).any fun target =>
    let newUnit := diUnitAt current target
    let oldUnit := diUnitAt previous target
    oldUnit.present && !newUnit.present && diDepends previous id target

/-- Boolean form of the legacy invalidation union. References are canonical sorted
ID lists, so list equality is set equality at the Swift boundary. -/
def diInvalid (current previous : Array DIUnit) (id : Nat) : Bool :=
  (diUnitAt current id).present &&
    (diSelfInvalidated current previous id ||
      diDependentOfSignatureChange current previous id ||
      diDependentOfDeletion current previous id)

/-- Propositional form of the legacy union: the declaration itself changed or
was added, or it is a current direct dependent of a signature change or a
removal. -/
def diInvalidSpec (current previous : Array DIUnit) (id : Nat) : Prop :=
  (diUnitAt current id).present ∧
    ((diSelfInvalidated current previous id = true ∨
      diDependentOfSignatureChange current previous id = true) ∨
      diDependentOfDeletion current previous id = true)

theorem diInvalid_true_iff_spec {current previous : Array DIUnit} {id : Nat} :
    diInvalid current previous id = true ↔ diInvalidSpec current previous id := by
  simp [diInvalid, diInvalidSpec]

/-- Current declaration IDs invalidated when moving from `previous` to `current`.
The result is the current-ID range filtered by the union predicate. -/
def diInvalidated (current previous : Array DIUnit) : List Nat :=
  (List.range current.size).filter fun id => diInvalid current previous id

theorem mem_diInvalidated {current previous : Array DIUnit} {id : Nat} :
    id ∈ diInvalidated current previous ↔ id < current.size ∧ diInvalid current previous id = true := by
  simp [diInvalidated]

theorem diInvalidated_sorted (current previous : Array DIUnit) :
    (diInvalidated current previous).Pairwise (· < ·) :=
  List.Pairwise.sublist List.filter_sublist List.pairwise_lt_range

end ParserProofs.DeclarationInvalidation
