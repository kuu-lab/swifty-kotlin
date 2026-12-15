import ParserProofs.WhenSiblingRetry

open ParserProofs.WhenSiblingRetry

namespace ParserProofs.Runtime.WhenSiblingRetryAttempts

structure Input where
  wasError : Bool
  conforms : Bool
  hasErrors : Bool

structure Result where
  candidates : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  ⟨attempts input.wasError input.conforms input.hasErrors⟩

end ParserProofs.Runtime.WhenSiblingRetryAttempts
