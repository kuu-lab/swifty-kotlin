import ParserProofs.FlowArgumentToCollect

namespace ParserProofs.Runtime.FlowBuilderReceiver

structure ReceiverInput where
  hasSession : Bool
  hasReceiver : Bool
  currentThis : Option UInt32
  outerThis : Option UInt32

structure ReceiverResult where
  lookupEmit : Bool

-- @describe scalar
def run (input : ReceiverInput) : ReceiverResult :=
  ⟨ParserProofs.FlowBuilderInference.shouldLookupEmit
    input.hasSession input.hasReceiver input.currentThis input.outerThis⟩

end ParserProofs.Runtime.FlowBuilderReceiver
