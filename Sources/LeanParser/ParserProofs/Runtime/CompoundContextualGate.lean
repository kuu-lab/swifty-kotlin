import ParserProofs.CompoundContextualArgument

namespace ParserProofs.Runtime.CompoundContextualGate

open ParserProofs.CompoundContextualArgument

structure Input where
  isInferableNestedCall : UInt8
  originalIsError : UInt8
  originalContainsNothing : UInt8
  hasCandidates : UInt8
  originalResolutionClean : UInt8

structure Result where
  eligible : UInt8
  shouldRetry : UInt8

-- @describe word
def run (input : Input) : Result :=
  let eligible := contextualEligibility
    (input.isInferableNestedCall != 0) (input.originalIsError != 0) (input.originalContainsNothing != 0)
  let retry := shouldRetryNestedCall eligible (input.hasCandidates != 0) (input.originalResolutionClean != 0)
  ⟨if eligible then 1 else 0, if retry then 1 else 0⟩

end ParserProofs.Runtime.CompoundContextualGate
