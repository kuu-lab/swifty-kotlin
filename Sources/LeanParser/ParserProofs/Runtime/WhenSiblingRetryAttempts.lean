import ParserProofs.WhenSiblingRetry

open ParserProofs.WhenSiblingRetry

namespace ParserProofs.Runtime.WhenSiblingRetryAttempts

structure Input where
  wasError : UInt8
  conforms : UInt8
  hasErrors : UInt8

structure Result where
  candidates : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  ⟨attempts (input.wasError != 0) (input.conforms != 0) (input.hasErrors != 0)⟩

end ParserProofs.Runtime.WhenSiblingRetryAttempts
