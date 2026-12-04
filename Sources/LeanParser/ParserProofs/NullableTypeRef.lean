set_option warningAsError true

namespace ParserProofs.NullableTypeRef

inductive LeafKind where
  | missing
  | nullableType
  | intersection
  deriving DecidableEq

inductive LeafAction where
  | reject
  | reuseRoot
  | reuseLeaf
  | replaceLeaf
  deriving DecidableEq

structure Modifiers where
  grouped : Bool
  nullable : Bool
  isSuspend : Bool
  hasContextReceivers : Bool

def leafAction (modifiers : Modifiers) (kind : LeafKind) (annotationDepth : Nat)
    (innerNullable : Bool) : LeafAction :=
  if modifiers.grouped && !modifiers.nullable && !modifiers.isSuspend &&
      !modifiers.hasContextReceivers then
    if kind == .missing && annotationDepth == 0 then .reject else .reuseRoot
  else match kind with
    | .missing => if modifiers.grouped then .reject else .reuseLeaf
    | .intersection =>
      if modifiers.grouped && modifiers.nullable then .reject else .reuseLeaf
    | .nullableType =>
      if !modifiers.grouped && innerNullable then .reuseLeaf else .replaceLeaf

def annotationOrder (action : LeafAction) (depth : Nat) : List Nat :=
  match action with
  | .reject | .reuseRoot => []
  | .reuseLeaf | .replaceLeaf => (List.range depth).reverse

theorem nullable_variant_reuses_leaf (depth : Nat) :
    leafAction ⟨false, true, false, false⟩ .nullableType depth true = .reuseLeaf ∧
    leafAction ⟨false, true, false, false⟩ .intersection depth false = .reuseLeaf ∧
    leafAction ⟨false, true, false, false⟩ .missing depth false = .reuseLeaf := by
  simp [leafAction]

theorem nullable_group_decisions (depth : Nat) (innerNullable : Bool) :
    leafAction ⟨true, true, false, false⟩ .nullableType depth innerNullable = .replaceLeaf ∧
    leafAction ⟨true, true, false, false⟩ .intersection depth innerNullable = .reject ∧
    leafAction ⟨true, false, false, false⟩ .nullableType depth innerNullable = .reuseRoot := by
  simp [leafAction]

theorem rewraps_innermost_first (depth : Nat) :
    annotationOrder .reuseLeaf (depth + 1) = depth :: annotationOrder .reuseLeaf depth ∧
    annotationOrder .replaceLeaf (depth + 1) = depth :: annotationOrder .replaceLeaf depth := by
  simp [annotationOrder, List.range_succ]

end ParserProofs.NullableTypeRef
