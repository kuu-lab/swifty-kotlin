import ParserProofs.ArtifactCacheLifecyclePlans

namespace ParserProofs.Tests.ManagedCachePrune

open ParserProofs.ManagedCachePrune

example : (plan 10 8 [⟨"a", 9, 1⟩, ⟨"b", 10, 8⟩, ⟨"c", 11, 9⟩]).mandatory = [0, 2] := by
  decide

example : (plan 0 3 [⟨"b", 1, 2⟩, ⟨"a", 1, 2⟩, ⟨"c", 0, 2⟩]).lru = [2, 1, 0] := by
  simp +decide [plan, oldestFirst, List.mergeSort]

example : (plan 0 2 [⟨"a", 0, 2⟩]).lru = [] := by
  decide

example :
    (plan 0 1 [⟨"a", 0, 0xffffffffffffffff⟩, ⟨"b", 0, 0xffffffffffffffff⟩]).reclaimBytes =
      0x1fffffffffffffffd := by
  decide

end ParserProofs.Tests.ManagedCachePrune
