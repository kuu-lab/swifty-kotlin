import ParserProofs.SemaReceiverExtension

namespace ParserProofs.Tests.DefinitelyNullReceiverMemberProbe

open ParserProofs.DefinitelyNullReceiverMemberProbe

private def accessible : CandidateFact := ⟨true, true, false⟩
private def privateInaccessible : CandidateFact := ⟨true, false, true⟩
private def internalInaccessible : CandidateFact := ⟨true, false, false⟩
private def missingSymbol : CandidateFact := ⟨false, false, false⟩

example : nullnessGate false true = .queryDeclaredType := by decide
example : nullnessGate true true = .none := by decide
example : nullnessGate false false = .none := by decide
example : nullnessGate true false = .none := by decide

example : declaredTypeGate true = .lookupDeclaredMembers := by decide
example : declaredTypeGate false = .none := by decide
example : preLookupAction false true true = .lookupDeclaredMembers := by decide
example : preLookupAction false true false = .none := by decide
example : preLookupAction true true true = .none := by decide
example : preLookupAction false false true = .none := by decide

example : selectCandidateFacts [] =
    { action := .none
      inaccessiblePrivateIndex := none
      accessibleIndexes := [] } := by decide

example : selectCandidateFacts [privateInaccessible, accessible] =
    { action := .resolveAccessible
      inaccessiblePrivateIndex := none
      accessibleIndexes := [1] } := by decide

example : selectCandidateFacts [missingSymbol, privateInaccessible, internalInaccessible] =
    { action := .inaccessiblePrivate
      inaccessiblePrivateIndex := some 1
      accessibleIndexes := [] } := by decide

example : selectCandidateFacts [missingSymbol, internalInaccessible] =
    { action := .none
      inaccessiblePrivateIndex := none
      accessibleIndexes := [] } := by decide

example : selectCandidateFacts [accessible, privateInaccessible, accessible] =
    { action := .resolveAccessible
      inaccessiblePrivateIndex := none
      accessibleIndexes := [0, 2] } := by decide

example : resolverOutcome true false = .unsafeCall := by decide
example : resolverOutcome true true = .unsafeCall := by decide
example : resolverOutcome false true = .unsafeCall := by decide
example : resolverOutcome false false = .none := by decide

end ParserProofs.Tests.DefinitelyNullReceiverMemberProbe
