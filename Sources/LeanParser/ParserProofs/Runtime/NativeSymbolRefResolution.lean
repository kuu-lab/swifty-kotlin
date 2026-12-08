import ParserProofs.NativeSymbolRefResolution

namespace ParserProofs.Runtime.NativeSymbolRefResolution

structure Input where
  hasParameter : UInt8
  hasInternalFunction : UInt8
  hasGlobal : UInt8
  hasExternalFunction : UInt8

structure Result where
  candidateCode : UInt8
  failureActionCode : UInt8

private def candidateCode : ParserProofs.NativeSymbolRefResolution.Candidate → UInt8
  | .zero => 0
  | .parameter => 1
  | .internalFunction => 2
  | .global => 3
  | .externalFunction => 4

private def failureActionCode : ParserProofs.NativeSymbolRefResolution.FailureAction → UInt8
  | .continueSearch => 1
  | .returnZero => 2

-- @describe scalar
def run (input : Input) : Result :=
  let candidate := ParserProofs.NativeSymbolRefResolution.select
    (input.hasParameter != 0)
    (input.hasInternalFunction != 0)
    (input.hasGlobal != 0)
    (input.hasExternalFunction != 0)
  ⟨candidateCode candidate, failureActionCode (ParserProofs.NativeSymbolRefResolution.failureAction candidate)⟩

end ParserProofs.Runtime.NativeSymbolRefResolution
