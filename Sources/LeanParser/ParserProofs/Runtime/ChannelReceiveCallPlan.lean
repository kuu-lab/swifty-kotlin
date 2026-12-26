import ParserProofs.CoroutineCallLoweringPlans

namespace ParserProofs.Runtime.ChannelReceiveCallPlan

structure Input where
  argumentCount : UInt8
  usesThrownChannel : Bool

structure Result where
  appendContinuationPlaceholder : Bool
  appendOutValueSlot : Bool
  appendOutThrownArgument : Bool
  allocateOutThrownSlot : Bool

-- @describe scalar
def run (input : Input) : Result :=
  let selection := ParserProofs.ChannelReceiveCallPlan.plan
    input.argumentCount.toNat input.usesThrownChannel
  ⟨selection.appendContinuationPlaceholder, selection.appendOutValueSlot,
    selection.appendOutThrownArgument, selection.allocateOutThrownSlot⟩

end ParserProofs.Runtime.ChannelReceiveCallPlan
