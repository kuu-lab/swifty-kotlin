import ParserProofs.CustomIteratorSelection

namespace ParserProofs.Runtime.CustomIteratorSelection

open ParserProofs.CustomIteratorSelection

structure ScanInput where
  bytes : ByteArray
  search : UInt8

structure ScanResult where
  decision : UInt64

private def decodeCandidate (bits : UInt8) : Candidate :=
  ⟨bits &&& 1 != 0, bits &&& 2 != 0, bits &&& 4 != 0, bits &&& 8 != 0,
    bits &&& 16 != 0, bits &&& 32 != 0, bits &&& 64 != 0⟩

private def decodeSearch : UInt8 → Option Search
  | 0 => some .iteratorMember
  | 1 => some .hasNextMember
  | 2 => some .nextMember
  | 3 => some .bundledExtension
  | _ => none

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match decodeSearch input.search with
  | none => ⟨UInt64.ofNat (UInt64.size - 1)⟩
  | some search =>
    match select search (input.bytes.toList.map decodeCandidate) with
    | .searchBundled => ⟨0⟩
    | .exhausted => ⟨1⟩
    | .candidate index => ⟨UInt64.ofNat (index + 2)⟩

end ParserProofs.Runtime.CustomIteratorSelection
