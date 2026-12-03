import ParserProofs.ManifestMerge

namespace ParserProofs.Tests

open ParserProofs

def leaf (keyId : Nat) (attrs : List (Nat × Nat) := []) : MMNode := ⟨keyId, keyId, attrs, []⟩

-- new key appends at the end, preserving existing order.
example : ((mmMergeChild 100 (leaf 3) ⟨1, 1, [], [leaf 2]⟩ [] []).children.map MMNode.keyId) == [2, 3] := by
  native_decide

-- removed path leaves the parent unchanged.
example : (mmMergeChild 100 (leaf 3) ⟨1, 1, [], [leaf 2]⟩ [] [[3]]) == ⟨1, 1, [], [leaf 2]⟩ := by
  native_decide

-- matching key: existing attributes win, missing are added.
example : (mmMergeChild 100 (leaf 2 [(10, 100), (11, 101)]) ⟨1, 1, [], [leaf 2 [(10, 200)]]⟩ [] []) ==
    ⟨1, 1, [], [leaf 2 [(10, 200), (11, 101)]]⟩ := by native_decide

-- nested merge recurses into the matching child.
example : (mmMergeChild 100 ⟨2, 2, [], [leaf 5]⟩ ⟨1, 1, [], [leaf 2]⟩ [] []) ==
    ⟨1, 1, [], [⟨2, 2, [], [leaf 5]⟩]⟩ := by native_decide

-- deeper recursion path uses the child's key path.
example : (mmMergeChild 100 ⟨2, 2, [], [leaf 5]⟩ ⟨1, 1, [], [leaf 2]⟩ [] [[2, 5]]) ==
    ⟨1, 1, [], [leaf 2]⟩ := by native_decide

-- a deeper non-removed grandchild still merges.
example : (mmMergeChild 100 ⟨2, 2, [], [leaf 5]⟩ ⟨1, 1, [], [⟨2, 2, [], [leaf 5 [(7, 70)]]⟩]⟩ [] []) ==
    ⟨1, 1, [], [⟨2, 2, [], [leaf 5 [(7, 70)]]⟩]⟩ := by native_decide

-- multiple children merge in order.
example : ((mmMergeChildren 100 [leaf 3, leaf 4] ⟨1, 1, [], []⟩ [] []).children.map MMNode.keyId) == [3, 4] := by
  native_decide

-- mergeChildren order: later children see earlier merges.
example : (mmMergeChildren 100 [leaf 3 [(9, 90)], leaf 3 [(9, 91), (8, 80)]] ⟨1, 1, [], []⟩ [] []) ==
    ⟨1, 1, [], [leaf 3 [(9, 90), (8, 80)]]⟩ := by native_decide

end ParserProofs.Tests
