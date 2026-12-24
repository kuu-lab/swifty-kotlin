import ParserProofs.MemberApplicabilityScope
import ParserProofs.NullableAnyExtensionFallback

section

/-! ## MemberApplicabilityScope -/

namespace ParserProofs.Tests.MemberApplicabilityScope

open ParserProofs.MemberApplicabilityScope

private def member (symbol : Nat) (mask : Nat) : CandidateFacts :=
  ⟨symbol, true, false, false, true, true, [mask]⟩

example : seedPlan 2 [] [member 10 1] =
    probingPlan [10] 0 [] := by decide

example :
    let original := [member 20 2]
    seedPlan 2 original [] = probingPlan [20] 1 [] := by
  decide

example :
    let state := ⟨[1, 2], [3], [4]⟩
    afterProbePlan .deferred state = finalPlan [3] [4] [] := by
  decide

example :
    retryAdmission 0 kindFunction 0 1 = true ∧
      retryAdmission 0 kindConstructor 0 1 = true ∧
      retryAdmission 1 kindFunction 0 1 = false ∧
      retryAdmission 0 kindFunction 1 1 = false ∧
      retryAdmission 0 kindFunction 0 0 = false := by
  decide

end ParserProofs.Tests.MemberApplicabilityScope

end

section

/-! ## NullableAnyExtensionFallback -/

namespace ParserProofs.Tests.NullableAnyExtensionFallback

open ParserProofs.NullableAnyExtensionFallback

example : selectResult eligibleToString = .stringResult := by decide
example : selectResult { eligibleToString with memberName := .hashCode } = .intResult := by decide
example : selectResult { eligibleToString with isClassNameReceiver := true } = .noFallback := by decide
example : selectResult { eligibleToString with safeCall := true } = .noFallback := by decide
example : selectResult { eligibleToString with hasArguments := true } = .noFallback := by decide
example : selectResult { eligibleToString with hasExplicitTypeArguments := true } = .noFallback := by decide
example : selectResult { eligibleToString with isExplicitCall := false } = .noFallback := by decide
example : selectResult { eligibleToString with hasInvisibleCandidates := true } = .noFallback := by decide
example : selectResult { eligibleToString with receiverNullable := false } = .noFallback := by decide
example : selectResult { eligibleToString with hasApplicableNullableExtension := true } = .noFallback := by decide
example : selectResult { eligibleToString with memberName := .other } = .noFallback := by decide

end ParserProofs.Tests.NullableAnyExtensionFallback

end
