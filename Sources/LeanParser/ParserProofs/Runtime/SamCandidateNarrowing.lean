import ParserProofs.SemaOverrideDispatch

namespace ParserProofs.Runtime.SamCandidateNarrowing

structure ScanInput where
  bytes : ByteArray
  candidateCount : UInt64
  checkedArgumentCount : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let count := input.candidateCount.toNat
  let width := input.checkedArgumentCount.toNat
  if input.bytes.size != count * width then ⟨#[]⟩
  else
    let selected := narrowPositionalCandidates (List.range count) fun candidate =>
      (List.range width).map fun argument => input.bytes.get! (candidate * width + argument) != 0
    ⟨selected.toArray.map Nat.toUInt64⟩

end ParserProofs.Runtime.SamCandidateNarrowing
