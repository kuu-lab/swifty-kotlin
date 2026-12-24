import ParserProofs.IterationResolutionPlans

namespace ParserProofs.Runtime.LoopIteratorReceiver

structure Input where
  resolvedCall : UInt8
  directIterator : UInt8
  identityExtension : UInt8

structure Result where
  receiver : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  match ParserProofs.LoopOperatorResolution.iteratorReceiver
    (input.resolvedCall != 0) (input.directIterator != 0) (input.identityExtension != 0) with
  | .callResult => ⟨0⟩
  | .receiverItself => ⟨1⟩
  | .missing => ⟨2⟩

end ParserProofs.Runtime.LoopIteratorReceiver
