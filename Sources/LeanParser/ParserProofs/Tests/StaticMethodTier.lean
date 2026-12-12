import ParserProofs.StaticMethodTier

set_option warningAsError true

namespace ParserProofs.Tests.StaticMethodTier

open ParserProofs.StaticMethodTier

private def owner : Nat := 42
private def valid : CandidateFacts := ⟨true, true, some owner, true, true⟩
private def wrongOwner : CandidateFacts := ⟨true, true, some 9, true, true⟩
private def noParent : CandidateFacts := ⟨true, true, none, true, true⟩
private def receiverExtension : CandidateFacts := ⟨true, true, some owner, true, false⟩
private def constructorFact : CandidateFacts := ⟨true, false, some owner, true, true⟩
private def missingSymbol : CandidateFacts := ⟨false, true, some owner, true, true⟩

#guard candidatePlan .qualified owner [wrongOwner, valid] == .candidates [1]
#guard candidatePlan .qualified owner [noParent, receiverExtension, constructorFact, missingSymbol] == .shortNameFallback
#guard candidatePlan .shortName owner [noParent, receiverExtension] == .noCandidates
#guard visibilityPlan [.visible, .invisible, .visible] == .diagnoseInvisible 1
#guard visibilityPlan [.elided, .visible, .elided, .visible] == .resolveVisible [1, 3]
#guard visibilityPlan [.elided] == .fallthrough

end ParserProofs.Tests.StaticMethodTier
