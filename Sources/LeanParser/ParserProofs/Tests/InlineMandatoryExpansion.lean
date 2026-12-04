import ParserProofs.InlineMandatoryExpansion

namespace ParserProofs.Tests.InlineMandatoryExpansion

open ParserProofs.InlineMandatoryExpansion

private def input (hasKnown body declaredExists declaredMatches externalMatches : Bool)
    (candidateCount : Nat) (uniqueBody : Bool) : IMEInput :=
  { hasKnown := hasKnown, knownBodyless := body, declaredExists := declaredExists,
    declaredMatches := declaredMatches, externalMatches := externalMatches,
    candidateCount := candidateCount, uniqueCandidateBodyless := uniqueBody }

#guard imeDecide (input true false true true false 1 true) == false
#guard imeDecide (input true true true true false 0 false) == true
#guard imeDecide (input true true false false false 0 false) == true
#guard imeDecide (input true true true false true 0 false) == true
#guard imeDecide (input true true true false false 1 true) == true
#guard imeDecide (input true true true false false 1 false) == false
#guard imeDecide (input true true true false false 2 true) == false
#guard imeDecide (input false false false false false 1 true) == true
#guard imeDecide (input false false false false false 0 false) == false

end ParserProofs.Tests.InlineMandatoryExpansion
