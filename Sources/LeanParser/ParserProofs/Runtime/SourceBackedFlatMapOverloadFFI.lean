import ParserProofs.SourceBackedFlatMapOverload

set_option warningAsError true

namespace ParserProofs.Runtime.SourceBackedFlatMapOverloadFFI

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

def failure : UInt64 := 18446744073709551615

def readValues (context : USize) (count : Nat) : IO (List UInt64) := do
  let mut values := []
  for index in List.range count do
    values := readInput context (UInt64.ofNat index) :: values
  return values.reverse

def inputAt (values : List UInt64) (index : Nat) : UInt64 :=
  values.getD index 0

def decodeCandidates : Nat → List UInt64 → List FlatMapCandidate
  | 0, _ => []
  | Nat.succ remaining,
      isFunction :: isSourceBacked :: hasSignature :: parameterCount :: hasReceiver ::
        receiverIsIterable :: hasTransformFunction :: transformReturnsSequence :: rest =>
      { isFunction := isFunction != 0
        isSourceBacked := isSourceBacked != 0
        hasSignature := hasSignature != 0
        parameterCount := parameterCount.toNat
        hasReceiver := hasReceiver != 0
        receiverIsIterable := receiverIsIterable != 0
        hasTransformFunction := hasTransformFunction != 0
        transformReturnsSequence := transformReturnsSequence != 0 } ::
        decodeCandidates remaining rest
  | Nat.succ _, _ => []

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount < 3 then
    return failure
  let values ← readValues context inputCount.toNat
  let family := match (inputAt values 0).toNat with
    | 0 => some FlatMapFamily.sequence
    | 1 => some FlatMapFamily.iterable
    | _ => none
  let lambdaReturnsSequenceWord := inputAt values 1
  let candidateCount := (inputAt values 2).toNat
  if family.isNone || lambdaReturnsSequenceWord > 1 || inputCount.toNat != 3 + candidateCount * 8 then
    return failure
  let candidates := decodeCandidates candidateCount (values.drop 3)
  if candidates.length != candidateCount then
    return failure
  let family := family.getD .sequence
  let selected := selectSourceBackedFlatMapOverload family (lambdaReturnsSequenceWord != 0) candidates
  let output := selected.map UInt64.ofNat |>.getD failure
  writeOutput context 0 output
  return 1

@[export kswiftk_lean_source_backed_flat_map_overload_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.SourceBackedFlatMapOverloadFFI
