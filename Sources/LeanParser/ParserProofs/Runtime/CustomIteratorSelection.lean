import ParserProofs.IterationResolutionPlans

namespace ParserProofs.Runtime.CustomIteratorSelection

open ParserProofs.CustomIteratorSelection

structure ScanInput where
  bytes : ByteArray
  search : Search

structure ScanResult where
  decision : UInt64

private def decodeCandidate (bits : UInt8) : Candidate :=
  ⟨bits &&& 1 != 0, bits &&& 2 != 0, bits &&& 4 != 0, bits &&& 8 != 0,
    bits &&& 16 != 0, bits &&& 32 != 0, bits &&& 64 != 0⟩

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match select input.search (input.bytes.toList.map decodeCandidate) with
  | .searchBundled => ⟨0⟩
  | .exhausted => ⟨1⟩
  | .candidate index => ⟨UInt64.ofNat (index + 2)⟩

end ParserProofs.Runtime.CustomIteratorSelection
