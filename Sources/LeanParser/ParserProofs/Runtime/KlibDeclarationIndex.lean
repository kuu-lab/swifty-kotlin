import Std.Data.HashSet
import ParserProofs.Runtime.KlibChunkInt32

namespace ParserProofs.Runtime.KlibDeclarationIndex

structure Input where
  bytes : ByteArray

inductive Status where
  | success | truncated | invalidCount | invalidCoordinates | duplicate
  deriving DecidableEq

structure Result where
  status : Status
  detail : UInt32
  triples : Array UInt64

private def read (bytes : ByteArray) (pos : Nat) : UInt32 :=
  (KlibChunkInt32.run ⟨bytes.size.toUInt64, pos.toUInt64,
    bytes[pos]!, bytes[pos+1]!, bytes[pos+2]!, bytes[pos+3]!⟩).bits

def validCoordinates (header limit : Nat) (offset size : UInt32) : Bool :=
  offset < 0x80000000 && size < 0x80000000 &&
    header <= offset.toNat && offset.toNat + size.toNat <= limit

theorem headerExcluded (header limit : Nat) (offset size : UInt32)
    (inside : offset.toNat < header) :
    validCoordinates header limit offset size = false := by
  simp [validCoordinates, Nat.not_le_of_gt inside]

-- @describe word
def run (input : Input) : Result := Id.run do
  let bytes := input.bytes
  if bytes.size < 4 then return ⟨.truncated, 0, #[]⟩
  let count := read bytes 0
  let header := 4 + count.toNat * 12
  if count >= 0x80000000 || header > bytes.size then return ⟨.invalidCount, count, #[]⟩
  let mut seen : Std.HashSet UInt32 := {}
  let mut triples := Array.emptyWithCapacity (3 * count.toNat)
  for index in [:count.toNat] do
    let pos := 4 + 12 * index
    let key := read bytes pos
    let offset := read bytes (pos + 4)
    let size := read bytes (pos + 8)
    if !validCoordinates header bytes.size offset size then return ⟨.invalidCoordinates, key, #[]⟩
    if seen.contains key then return ⟨.duplicate, key, #[]⟩
    seen := seen.insert key
    triples := ((triples.push key.toUInt64).push offset.toUInt64).push size.toUInt64
  return ⟨.success, 0, triples⟩

end ParserProofs.Runtime.KlibDeclarationIndex
