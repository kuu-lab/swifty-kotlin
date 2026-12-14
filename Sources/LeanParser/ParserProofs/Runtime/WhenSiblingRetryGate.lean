import ParserProofs.WhenSiblingRetry

open ParserProofs.WhenSiblingRetry

namespace ParserProofs.Runtime.WhenSiblingRetryGate

structure Input where
  hasExpectedType : UInt8

structure Result where
  willPlan : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  ⟨if enabled (input.hasExpectedType != 0) then 1 else 0⟩

end ParserProofs.Runtime.WhenSiblingRetryGate
