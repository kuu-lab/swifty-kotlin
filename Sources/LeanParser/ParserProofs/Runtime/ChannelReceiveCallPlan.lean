import ParserProofs.ChannelReceiveCallPlan

namespace ParserProofs.Runtime.ChannelReceiveCallPlan

structure Input where
  argumentCount : UInt8
  usesThrownChannel : UInt8

structure Result where
  flags : UInt8

def encode (selection : ParserProofs.ChannelReceiveCallPlan.Plan) : UInt8 :=
  let continuation : UInt8 := if selection.appendContinuationPlaceholder then 1 else 0
  let outValue : UInt8 := if selection.appendOutValueSlot then 2 else 0
  let outThrownArgument : UInt8 := if selection.appendOutThrownArgument then 4 else 0
  let outThrownSlot : UInt8 := if selection.allocateOutThrownSlot then 8 else 0
  continuation + outValue + outThrownArgument + outThrownSlot

-- @describe scalar
def run (input : Input) : Result :=
  let selection := ParserProofs.ChannelReceiveCallPlan.plan
    input.argumentCount.toNat (input.usesThrownChannel != 0)
  ⟨encode selection⟩

end ParserProofs.Runtime.ChannelReceiveCallPlan
