import ParserProofs.SourceBackedFlatMapOverload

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

example : selectSourceBackedFlatMapOverload .sequence true
    [ineligibleCandidate, candidate false true false, candidate false true true] = some 2 := by
  rfl

example : selectSourceBackedFlatMapOverload .sequence true
    [candidate false true false, candidate false true true] = some 1 := by
  rfl

example : selectSourceBackedFlatMapOverload .iterable true
    [candidate false true true, candidate true true false, candidate true true true] = some 2 := by
  rfl

example : selectSourceBackedFlatMapOverload .sequence true
    [candidate false false false, candidate false true false] = some 0 := by
  rfl

example : selectSourceBackedFlatMapOverload .iterable false
    [candidate false true true, candidate true true false] = some 1 := by
  rfl

example : selectSourceBackedFlatMapOverload .sequence true [] = none := by
  rfl

end ParserProofs.Tests.SourceBackedFlatMapOverload
