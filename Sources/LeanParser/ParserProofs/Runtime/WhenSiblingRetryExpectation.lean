import ParserProofs.WhenSiblingRetry

open ParserProofs.WhenSiblingRetry

namespace ParserProofs.Runtime.WhenSiblingRetryExpectation

structure Input where
  siblingCount : UInt64
  includesCurrent : Bool

structure Result where
  source : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  ⟨expectation input.siblingCount.toNat input.includesCurrent⟩

end ParserProofs.Runtime.WhenSiblingRetryExpectation
