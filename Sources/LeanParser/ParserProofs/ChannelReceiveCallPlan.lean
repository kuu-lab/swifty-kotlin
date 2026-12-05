namespace ParserProofs.ChannelReceiveCallPlan

structure Plan where
  appendContinuationPlaceholder : Bool
  appendOutValueSlot : Bool
  appendOutThrownArgument : Bool
  allocateOutThrownSlot : Bool
  deriving DecidableEq

def plan (argumentCount : Nat) (usesThrownChannel : Bool) : Plan :=
  { appendContinuationPlaceholder := argumentCount == 1
    appendOutValueSlot := true
    appendOutThrownArgument := true
    allocateOutThrownSlot := usesThrownChannel }

theorem continuation_placeholder_iff (argumentCount : Nat) (usesThrownChannel : Bool) :
    (plan argumentCount usesThrownChannel).appendContinuationPlaceholder = true ↔ argumentCount = 1 := by
  simp [plan]

theorem value_slot_argument_always_appended (argumentCount : Nat) (usesThrownChannel : Bool) :
    (plan argumentCount usesThrownChannel).appendOutValueSlot = true := by
  simp [plan]

theorem thrown_argument_always_appended (argumentCount : Nat) (usesThrownChannel : Bool) :
    (plan argumentCount usesThrownChannel).appendOutThrownArgument = true := by
  simp [plan]

theorem thrown_slot_iff (argumentCount : Nat) (usesThrownChannel : Bool) :
    (plan argumentCount usesThrownChannel).allocateOutThrownSlot = usesThrownChannel := by
  simp [plan]

end ParserProofs.ChannelReceiveCallPlan
