import ParserProofs.LocalOperatorExtension

namespace ParserProofs.Runtime.LocalOperatorExtensionFFI

open ParserProofs.LocalOperatorExtension

@[extern "kswiftk_lean_local_operator_extension_query"]
opaque query (context candidate fact : USize) : UInt8

@[extern "kswiftk_lean_local_operator_extension_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

def factIndex : CandidateFact → USize
  | .hasLocalBinding => 0
  | .hasSymbol => 1
  | .isFunction => 2
  | .isLocalFunction => 3
  | .isOperatorFunction => 4
  | .hasSignature => 5
  | .hasDeclaredReceiver => 6
  | .declaresExtensionReceiver => 7
  | .isHidden => 8
  | .isAccessible => 9
  | .isReplacedExpect => 10
  | .receiverMatches => 11
  | .isViable => 12

@[export kswiftk_lean_local_operator_extension_compute]
def compute (context candidateCount : USize) (receiverIsError hasCall : UInt8) : IO UInt64 := do
  let selected := select (receiverIsError != 0) candidateCount.toNat (hasCall != 0) fun candidate fact =>
    query context (USize.ofNat candidate) (factIndex fact) != 0
  let mut written := 0
  for candidate in selected do
    writeWord context candidate.toUInt64
    written := written + 1
  return written.toUInt64

end ParserProofs.Runtime.LocalOperatorExtensionFFI
