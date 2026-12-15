import ParserProofs.WhenSiblingRetry

open ParserProofs.WhenSiblingRetry

namespace ParserProofs.Runtime.WhenSiblingRetryGate

structure Input where
  hasExpectedType : Bool

structure Result where
  willPlan : Bool

-- @describe scalar
def run (input : Input) : Result :=
  ⟨enabled input.hasExpectedType⟩

end ParserProofs.Runtime.WhenSiblingRetryGate
