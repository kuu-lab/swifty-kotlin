import ParserProofs.CompoundContextualArgument

namespace ParserProofs.Runtime.CompoundContextualDiagnostic

open ParserProofs.CompoundContextualArgument

structure Input where
  retryEmittedError : UInt8
  recoveredIsError : UInt8
  recoveredContainsError : UInt8
  hasRemovedDiagnostics : UInt8

structure Result where
  restore : UInt8

-- @describe word
def run (input : Input) : Result :=
  let restore := shouldRestoreDiagnostics
    (input.retryEmittedError != 0) (input.recoveredIsError != 0)
    (input.recoveredContainsError != 0) (input.hasRemovedDiagnostics != 0)
  ⟨if restore then 1 else 0⟩

end ParserProofs.Runtime.CompoundContextualDiagnostic
