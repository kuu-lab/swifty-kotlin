import ParserProofs.SemaReceiverExtension
import ParserProofs.Runtime.SemaReceiverExtensionRuntime

set_option warningAsError true

namespace ParserProofs.Tests.SourceBackedFlatMapOverload

open ParserProofs

def candidate (receiverIsIterable hasTransformFunction transformReturnsSequence : Bool) :
    FlatMapCandidate := {
  isFunction := true
  isSourceBacked := true
  hasSignature := true
  parameterCount := 1
  hasReceiver := true
  receiverIsIterable := receiverIsIterable
  hasTransformFunction := hasTransformFunction
  transformReturnsSequence := transformReturnsSequence
}

def ineligibleCandidate : FlatMapCandidate := {
  isFunction := false
  isSourceBacked := true
  hasSignature := true
  parameterCount := 1
  hasReceiver := true
  receiverIsIterable := true
  hasTransformFunction := true
  transformReturnsSequence := true
}

example : selectSourceBackedFlatMapOverload true
    [ineligibleCandidate, candidate true true false, candidate true true true] = some 2 := by
  rfl

example : selectSourceBackedFlatMapOverload true
    [candidate true true false, candidate true true true] = some 1 := by
  rfl

example : selectSourceBackedFlatMapOverload true
    [candidate false true true, candidate true true false, candidate true true true] = some 2 := by
  rfl

example : selectSourceBackedFlatMapOverload true
    [candidate true false false, candidate true true false] = some 0 := by
  rfl

example : selectSourceBackedFlatMapOverload false
    [candidate false true true, candidate true true false] = some 1 := by
  rfl

example : selectSourceBackedFlatMapOverload true [] = none := by
  rfl

end ParserProofs.Tests.SourceBackedFlatMapOverload

namespace ParserProofs.Tests.SourceBackedFlatMapTypedWire

open ParserProofs.Runtime.SourceBackedFlatMapOverloadTyped

#guard !(run ⟨#[1, 0]⟩).valid
#guard !(run ⟨#[2, 0, 0]⟩).valid
#guard !(run ⟨#[0, 0, 0]⟩).valid
#guard !(run ⟨#[0, 1, 1, 1, 1, 1, 1, 1, 0, 1, 1]⟩).valid
#guard !(run ⟨#[1, 2, 0]⟩).valid
#guard !(run ⟨#[1, 1, 1]⟩).valid
#guard (run ⟨#[1, 0, 0]⟩).valid
#guard (run ⟨#[1, 0, 0]⟩).selected == UInt64.ofNat 18446744073709551615
#guard (run ⟨#[1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]⟩).selected == 0
#guard (run ⟨#[1, 1, 1, 1, 1, 1, 1, 1, 0, 1, 1]⟩).valid
#guard (run ⟨#[1, 1, 1, 1, 1, 1, 1, 1, 0, 1, 1]⟩).selected == UInt64.ofNat 18446744073709551615

end ParserProofs.Tests.SourceBackedFlatMapTypedWire
