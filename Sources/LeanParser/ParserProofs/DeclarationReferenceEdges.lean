set_option warningAsError true

namespace ParserProofs.DeclarationReferenceEdges

/-- Strings are interned by the Swift transport layer; only equality matters here. -/
structure DGDecl where
  id : Nat
  name : Nat
  identifiers : List Nat
  deriving DecidableEq

def dgContains (values : List Nat) (needle : Nat) : Bool :=
  values.any (· == needle)

def dgReferenceTargets (declarations : List DGDecl) (conventions : List Nat) (source : DGDecl) : List DGDecl :=
  declarations.filter fun target =>
    target.id != source.id &&
      (dgContains source.identifiers target.name || dgContains conventions target.name)

def dgReferencesFor (declarations : List DGDecl) (conventions : List Nat) (source : DGDecl) : List Nat :=
  (dgReferenceTargets declarations conventions source).map DGDecl.id

theorem dgReferenceTargets_membership
    (declarations : List DGDecl) (conventions : List Nat) (source target : DGDecl) :
    target ∈ dgReferenceTargets declarations conventions source ↔
      target ∈ declarations ∧
        target.id != source.id ∧
          (dgContains source.identifiers target.name || dgContains conventions target.name) = true := by
  simp [dgReferenceTargets]

def dgBuild (declarations : List DGDecl) (conventions : List Nat) : List (List Nat) :=
  declarations.map fun source => dgReferencesFor declarations conventions source

private def dgDecl (id name : Nat) (identifiers : List Nat) : DGDecl := ⟨id, name, identifiers⟩

theorem dgReference_edges_include_overloads_and_conventions_but_not_self_or_unknown :
    dgBuild
      [dgDecl 1 10 [10], dgDecl 2 10 [10, 30], dgDecl 3 20 [], dgDecl 4 30 [], dgDecl 5 99 []]
      [20]
    =
      [[2, 3], [1, 3, 4], [], [3], [3]] := by
  native_decide

theorem dgReference_edges_do_not_depend_on_declaration_input_order :
    dgReferencesFor [dgDecl 1 10 [], dgDecl 2 10 [], dgDecl 3 20 []] [20] (dgDecl 1 10 []) =
      dgReferencesFor [dgDecl 3 20 [], dgDecl 2 10 [], dgDecl 1 10 []] [20] (dgDecl 1 10 []) := by
  native_decide

end ParserProofs.DeclarationReferenceEdges
