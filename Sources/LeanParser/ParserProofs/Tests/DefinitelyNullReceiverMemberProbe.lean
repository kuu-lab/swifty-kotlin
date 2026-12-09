import ParserProofs.DefinitelyNullReceiverMemberProbe

namespace ParserProofs.Tests.DefinitelyNullReceiverMemberProbe

open ParserProofs.DefinitelyNullReceiverMemberProbe

private def accessible : CandidateFact := ⟨true, true, false⟩
private def privateInaccessible : CandidateFact := ⟨true, false, true⟩
private def internalInaccessible : CandidateFact := ⟨true, false, false⟩
private def missingSymbol : CandidateFact := ⟨false, false, false⟩

example : nullnessGate false true = .queryDeclaredType := by native_decide
example : nullnessGate true true = .none := by native_decide
example : nullnessGate false false = .none := by native_decide
example : nullnessGate true false = .none := by native_decide

example : declaredTypeGate true = .lookupDeclaredMembers := by native_decide
example : declaredTypeGate false = .none := by native_decide
example : preLookupAction false true true = .lookupDeclaredMembers := by native_decide
example : preLookupAction false true false = .none := by native_decide
example : preLookupAction true true true = .none := by native_decide
example : preLookupAction false false true = .none := by native_decide

example : selectCandidateFacts [] =
    { action := .none
      inaccessiblePrivateIndex := none
      accessibleIndexes := [] } := by native_decide

example : selectCandidateFacts [privateInaccessible, accessible] =
    { action := .resolveAccessible
      inaccessiblePrivateIndex := none
      accessibleIndexes := [1] } := by native_decide

example : selectCandidateFacts [missingSymbol, privateInaccessible, internalInaccessible] =
    { action := .inaccessiblePrivate
      inaccessiblePrivateIndex := some 1
      accessibleIndexes := [] } := by native_decide

example : selectCandidateFacts [missingSymbol, internalInaccessible] =
    { action := .none
      inaccessiblePrivateIndex := none
      accessibleIndexes := [] } := by native_decide

example : selectCandidateFacts [accessible, privateInaccessible, accessible] =
    { action := .resolveAccessible
      inaccessiblePrivateIndex := none
      accessibleIndexes := [0, 2] } := by native_decide

example : resolverOutcome true false = .unsafeCall := by native_decide
example : resolverOutcome true true = .unsafeCall := by native_decide
example : resolverOutcome false true = .unsafeCall := by native_decide
example : resolverOutcome false false = .none := by native_decide

end ParserProofs.Tests.DefinitelyNullReceiverMemberProbe
