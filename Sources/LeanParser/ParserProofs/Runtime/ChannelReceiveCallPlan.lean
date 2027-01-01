import ParserProofs.CoroutineCallLoweringPlans

namespace ParserProofs.Runtime.ChannelReceiveCallPlan

structure Input where
  argumentCount : UInt8
  usesThrownChannel : Bool

-- @describe scalar
def run (input : Input) : ParserProofs.ChannelReceiveCallPlan.Plan :=
  ParserProofs.ChannelReceiveCallPlan.plan input.argumentCount.toNat input.usesThrownChannel

end ParserProofs.Runtime.ChannelReceiveCallPlan
