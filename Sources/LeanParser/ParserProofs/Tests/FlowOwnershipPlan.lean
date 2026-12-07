import ParserProofs.FlowOwnershipPlan

namespace ParserProofs.Tests.FlowOwnershipPlan

open ParserProofs.FlowOwnershipPlan

example :
    eligibleRootPositions #[{ root := 0, aliases := #[0, 1, 2] }] #[] #[] = #[0] := by
  native_decide

example :
    eligibleRootPositions #[{ root := 0, aliases := #[0, 1, 2] }] #[2] #[] = #[] := by
  native_decide

example :
    eligibleRootPositions #[{ root := 0, aliases := #[0, 1, 2] }] #[]
      #[{ familyIndex := 0, values := #[2] }] = #[] := by
  native_decide

example :
    eligibleRootPositions #[{ root := 0, aliases := #[0, 1, 2] }] #[]
      #[{ familyIndex := 0, values := #[0] }] = #[0] := by
  native_decide

example :
    eligibleRootPositions #[
      { root := 0, aliases := #[0, 1] },
      { root := 2, aliases := #[2, 3] }
    ] #[1] #[{ familyIndex := 1, values := #[3] }] = #[] := by
  native_decide

end ParserProofs.Tests.FlowOwnershipPlan
