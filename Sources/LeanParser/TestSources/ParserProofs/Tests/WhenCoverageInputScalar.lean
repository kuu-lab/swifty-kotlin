import ParserProofs.Runtime.FrontendControlFlowRuntime

namespace ParserProofs.Tests.WhenCoverageInputScalar

open ParserProofs.Runtime.WhenCoverageInputActions

private theorem selectInputFitsUInt8 (k v t c h n g : Nat) :
    WhenCoverageInputSelection.selectInput k v t c h n g < 256 := by
  unfold WhenCoverageInputSelection.selectInput
  split <;> (repeat' split) <;> omega

example (input : Input) :
    (run input).actions.toNat =
      WhenCoverageInputSelection.selectInput
        input.conditionKind.toNat input.conditionValue.toNat input.conditionTypeIsBoolean.toNat
        input.checksSubject.toNat input.hasTargetType.toNat input.isNegated.toNat input.isGuarded.toNat := by
  change (WhenCoverageInputSelection.selectInput _ _ _ _ _ _ _) % 256 = _
  exact Nat.mod_eq_of_lt (selectInputFitsUInt8 _ _ _ _ _ _ _)

end ParserProofs.Tests.WhenCoverageInputScalar
