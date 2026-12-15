import ParserProofs.FlowBuilderInference

namespace ParserProofs.Runtime.FlowBuilderReceiver

structure ReceiverInput where
  hasSession : UInt8
  hasReceiver : UInt8
  currentThis : UInt64
  outerThis : UInt64

structure ReceiverResult where
  lookupEmit : UInt8

private def decodeSymbol (word : UInt64) : Option UInt32 :=
  if word == 0 then none else some (word - 1).toUInt32

-- @describe scalar
def run (input : ReceiverInput) : ReceiverResult :=
  ⟨if ParserProofs.FlowBuilderInference.shouldLookupEmit
      (input.hasSession != 0) (input.hasReceiver != 0)
      (decodeSymbol input.currentThis) (decodeSymbol input.outerThis)
    then 1 else 0⟩

end ParserProofs.Runtime.FlowBuilderReceiver
