import ParserProofs.WhenSiblingRetry

open ParserProofs.WhenSiblingRetry

namespace ParserProofs.Runtime.WhenSiblingRetryExpectation

structure Input where
  siblingCount : UInt64
  includesCurrent : UInt8

structure Result where
  source : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  ⟨expectation input.siblingCount.toNat (input.includesCurrent != 0)⟩

end ParserProofs.Runtime.WhenSiblingRetryExpectation
