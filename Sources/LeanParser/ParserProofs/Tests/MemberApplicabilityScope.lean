import ParserProofs.MemberApplicabilityScope

namespace ParserProofs.Tests.MemberApplicabilityScope

open ParserProofs.MemberApplicabilityScope

private def member (symbol : Nat) (mask : Nat) : CandidateFacts :=
  ⟨symbol, true, false, false, true, true, [mask]⟩

example : seedPlan 2 [] [member 10 1] =
    probingPlan [10] 0 [] := by native_decide

example :
    let original := [member 20 2]
    seedPlan 2 original [] = probingPlan [20] 1 [] := by
  native_decide

example :
    let state := ⟨[1, 2], [3], [4]⟩
    afterProbePlan .deferred state = finalPlan [3] [4] [] := by
  native_decide

example :
    retryAdmission 0 kindFunction 0 1 = true ∧
      retryAdmission 0 kindConstructor 0 1 = true ∧
      retryAdmission 1 kindFunction 0 1 = false ∧
      retryAdmission 0 kindFunction 1 1 = false ∧
      retryAdmission 0 kindFunction 0 0 = false := by
  native_decide

end ParserProofs.Tests.MemberApplicabilityScope
