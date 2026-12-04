import ParserProofs.ComparableCharComponents

namespace ParserProofs.Runtime.ComparableCharComponents

open ParserProofs.ComparableCharComponents

structure ScanInput where
  bytes : ByteArray
  candidateCount : UInt64
  edgeCount : UInt64
  badCount : UInt64

structure ScanResult where
  words : Array UInt64

def uint16 (lo hi : UInt8) : Nat := lo.toNat + hi.toNat * 256

def parseEdges : List UInt8 → Nat → List (Nat × Nat)
  | _, 0 => []
  | aLo :: aHi :: bLo :: bHi :: rest, count + 1 =>
    (uint16 aLo aHi, uint16 bLo bHi) :: parseEdges rest count
  | _, _ => []

def parseBad : List UInt8 → Nat → List Nat
  | _, 0 => []
  | lo :: hi :: rest, count + 1 => uint16 lo hi :: parseBad rest count
  | _, _ => []

def run (input : ScanInput) : ScanResult :=
  let bytes := input.bytes.toList
  let edges := parseEdges bytes input.edgeCount.toNat
  let bad := parseBad (bytes.drop (input.edgeCount.toNat * 4)) input.badCount.toNat
  let selected := selectIndices input.candidateCount.toNat edges bad
  let words := UInt64.ofNat selected.length :: selected.map UInt64.ofNat
  ⟨words.toArray⟩

end ParserProofs.Runtime.ComparableCharComponents
