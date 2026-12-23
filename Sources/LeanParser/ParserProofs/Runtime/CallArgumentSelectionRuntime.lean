import ParserProofs.SemaOverrideDispatch

namespace ParserProofs.Runtime.CallArityEligibility

structure ScanInput where
  bytes : ByteArray
  defaultCount : UInt64
  parameterCount : UInt64
  argumentCount : UInt64

structure ScanResult where
  accepted : Bool

-- @describe word ParserProofs.Runtime.CallArityEligibility.run
def run (input : ScanInput) : ScanResult :=
  let flags := input.bytes.data.toList.map (· != 0)
  let defaults := flags.take input.defaultCount.toNat
  let varargs := flags.drop input.defaultCount.toNat
  let params : AMParams := ⟨varargs.toArray, defaults.toArray, #[]⟩
  ⟨params.acceptsArity input.parameterCount.toNat input.argumentCount.toNat⟩

end ParserProofs.Runtime.CallArityEligibility

namespace ParserProofs.Runtime.PositionalParameterIndex

structure Input where
  parameterCount : UInt64
  argumentIndex : UInt64
  firstVararg : Option UInt64

structure Result where
  slot : UInt8

-- @describe scalar ParserProofs.Runtime.PositionalParameterIndex.run
def run (input : Input) : Result :=
  let index := positionalParameterIndex input.parameterCount.toNat input.argumentIndex.toNat
    (input.firstVararg.map UInt64.toNat)
  match index with
  | none => ⟨0⟩
  | some selected => ⟨if selected == input.argumentIndex.toNat then 1 else 2⟩

end ParserProofs.Runtime.PositionalParameterIndex

namespace ParserProofs.Runtime.SamCandidateNarrowing

structure ScanInput where
  bytes : ByteArray
  candidateCount : UInt64
  checkedArgumentCount : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.SamCandidateNarrowing.run
def run (input : ScanInput) : ScanResult :=
  let count := input.candidateCount.toNat
  let width := input.checkedArgumentCount.toNat
  if input.bytes.size != count * width then ⟨#[]⟩
  else
    let selected := narrowPositionalCandidates (List.range count) fun candidate =>
      (List.range width).map fun argument => input.bytes.get! (candidate * width + argument) != 0
    ⟨selected.toArray.map Nat.toUInt64⟩

end ParserProofs.Runtime.SamCandidateNarrowing
