import ParserProofs.ExplicitImportTier

set_option warningAsError true

namespace ParserProofs.ExplicitImportTier.Tests

private def imported : ImportFact := ⟨[3, 2], none, false⟩
private def aliased : ImportFact := ⟨[3, 9], some 2, false⟩
private def wildcard : ImportFact := ⟨[3], none, true⟩
private def importedCandidate (fit viable : Bool) : CandidateFact := ⟨[3, 2], true, fit, viable⟩
private def samePackageCandidate : CandidateFact := ⟨[1, 2], true, false, true⟩

private def facts (imports : List ImportFact) (candidates : List CandidateFact) : Facts := {
  packagePath := [1]
  calleeName := some 2
  hasApplicableImplicitMembers := false
  hasFunctionalLiteralArgs := false
  imports := imports
  candidates := candidates
}

#guard explicitImportPaths [imported] 2 == [[3, 2]]
#guard explicitImportPaths [aliased] 2 == [[3, 9]]
#guard explicitImportPaths [wildcard] 2 == []
#guard finalCandidates (facts [imported] [samePackageCandidate, importedCandidate false true]) ==
  some [(importedCandidate false true, 1)]
#guard finalCandidates (facts [imported, imported] [importedCandidate false true, samePackageCandidate]) ==
  some [(importedCandidate false true, 0)]
#guard finalCandidates (facts [wildcard] [samePackageCandidate, importedCandidate false true]) == none
#guard finalCandidates (facts [imported] [samePackageCandidate, importedCandidate false false]) == none
#guard finalCandidates (facts [imported] [samePackageCandidate, importedCandidate false true, ⟨[9, 2], false, false, true⟩]) == none
#guard candidatesForPhase {
    facts [imported] [samePackageCandidate, importedCandidate false true, importedCandidate true true]
      with hasFunctionalLiteralArgs := true
  } .applicability == some [(importedCandidate true true, 2)]
#guard candidatesForPhase {
    facts [imported] [samePackageCandidate, importedCandidate false true]
      with hasApplicableImplicitMembers := true
  } .structural == none

end ParserProofs.ExplicitImportTier.Tests
