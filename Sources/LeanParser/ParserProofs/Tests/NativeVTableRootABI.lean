import ParserProofs.NativeVTableRootABI

namespace ParserProofs.NativeVTableRootABI.Tests

open ParserProofs.NativeVTableRootABI

private def candidate (slot distance symbol : Nat) (hasABI : Bool := true) : Candidate :=
  ⟨slot, some distance, symbol, hasABI⟩

theorem fartherNominalDeclarationWins :
    selectRootCandidateIndex 4 [candidate 4 0 90, candidate 4 2 3] = some 1 := by
  native_decide

theorem equalDistanceUsesLargerSymbolID :
    selectRootCandidateIndex 4 [candidate 4 2 8, candidate 4 2 9] = some 1 := by
  native_decide

theorem otherSlotsAndUnrecoverableABIsAreSkipped :
    selectRootCandidateIndex 4 [candidate 4 0 1, candidate 5 8 90, candidate 4 9 100 false] = some 0 := by
  native_decide

theorem missingNominalDistanceIsSkipped :
    selectRootCandidateIndex 4 [⟨4, none, 90, true⟩, candidate 4 0 1] = some 1 := by
  native_decide

theorem noEligibleDeclarationReturnsNone :
    selectRootCandidateIndex 4 [candidate 5 8 90, candidate 4 9 100 false] = none := by
  native_decide

end ParserProofs.NativeVTableRootABI.Tests
