import ParserProofs.ManagedCachePrune

namespace ParserProofs.Runtime.ManagedCachePrune

open ParserProofs.ManagedCachePrune

structure ScanInput where
  rows : ByteArray
  now : UInt64
  byteLimit : UInt64

structure ScanResult where
  reclaimLow : UInt64
  reclaimHigh : UInt64
  mandatoryCount : UInt64
  indices : Array UInt64

private def readWord (bytes : ByteArray) (offset : Nat) : UInt64 :=
  (List.range 8).foldl
    (fun word byte => word ||| (bytes[offset + byte]!.toUInt64 <<< (8 * byte).toUInt64)) 0

-- The Swift bridge supplies finite IEEE 754 timestamps. Map both zero encodings to the same key.
private def orderedTime (bits : UInt64) : UInt64 :=
  let sign : UInt64 := 0x8000000000000000
  if bits == sign then sign
  else if bits < sign then bits ||| sign
  else ~~~bits

-- Each row contains 64 namespace-name bytes followed by two little-endian words.
private def decodeRows (rows : ByteArray) : Option (Array Candidate) := do
  if rows.size % 80 != 0 then return ← none
  let mut candidates := #[]
  for index in [:rows.size / 80] do
    let offset := index * 80
    let name ← String.fromUTF8? (rows.extract offset (offset + 64))
    let lastUse := orderedTime (readWord rows (offset + 64))
    let allocatedBytes := readWord rows (offset + 72)
    candidates := candidates.push ⟨name, lastUse, allocatedBytes⟩
  return candidates

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match decodeRows input.rows with
  | none => ⟨0, 0, 0, #[]⟩
  | some candidates =>
    let cutoff := orderedTime ((Float.ofBits input.now) - 2592000.0).toBits
    let result := plan cutoff input.byteLimit candidates.toList
    ⟨result.reclaimBytes.toUInt64, (result.reclaimBytes / 2^64).toUInt64,
      result.mandatory.length.toUInt64, ((result.mandatory ++ result.lru).map Nat.toUInt64).toArray⟩

end ParserProofs.Runtime.ManagedCachePrune
