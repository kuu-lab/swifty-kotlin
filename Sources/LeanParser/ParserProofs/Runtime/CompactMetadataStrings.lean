import ParserProofs.CompactMetadataStrings

namespace ParserProofs.Runtime.CompactMetadataStrings

open ParserProofs.CompactMetadataStrings

structure ScanInput where
  bytes : ByteArray
  fieldCount : UInt64

structure ScanResult where
  words : Array UInt64

private def readBytes (bytes : ByteArray) (offset : Nat) : Option (ByteArray × Nat) := do
  let start := offset + 4
  guard (start ≤ bytes.size)
  let finish := start + readLength bytes offset
  guard (finish ≤ bytes.size)
  pure (bytes.extract start finish, finish)

-- Input tags encode nil, one UTF-8 spelling, or original UTF-8 followed by the canonical key.
private def readField (bytes : ByteArray) (offset : Nat) : Option (Option Entry × Nat) := do
  match ← bytes[offset]? with
  | 0 => pure (none, offset + 1)
  | 1 =>
    let (utf8, finish) ← readBytes bytes (offset + 1)
    let key ← String.fromUTF8? utf8
    pure (some ⟨key, utf8⟩, finish)
  | 2 =>
    let (utf8, next) ← readBytes bytes (offset + 1)
    let (canonicalUTF8, finish) ← readBytes bytes next
    let key ← String.fromUTF8? canonicalUTF8
    pure (some ⟨key, utf8⟩, finish)
  | _ => none

private def encodeTableFast (table : Table) : ByteArray := Id.run do
  let mut total := 0
  for utf8 in table.entries do
    total := total + 4 + utf8.size
  let mut bytes := ByteArray.emptyWithCapacity total
  for utf8 in table.entries do
    for byte in lengthPrefix utf8.size do
      bytes := bytes.push byte
    for byte in utf8 do
      bytes := bytes.push byte
  return bytes

private def scan (input : ScanInput) : Option (Array UInt64) := do
  let mut table := initial
  let mut indices := #[]
  let mut offset := 0
  for _ in [:input.fieldCount.toNat] do
    let (field, next) ← readField input.bytes offset
    let (index, updated) := intern table field
    table := updated
    indices := indices.push (wireIndex index).toUInt64
    offset := next
  guard (offset == input.bytes.size && table.entries.size < 2^32)
  let bytes := encodeTableFast table
  guard (bytes.size < 2^32)
  let mut words := #[table.entries.size.toUInt64, bytes.size.toUInt64] ++ indices
  for chunk in [:(bytes.size + 7) / 8] do
    let start := chunk * 8
    let mut word : UInt64 := 0
    for index in [:min 8 (bytes.size - start)] do
      word := word ||| (bytes[start + index]!.toUInt64 <<< (index * 8).toUInt64)
    words := words.push word
  pure words

-- @describe word
def run (input : ScanInput) : ScanResult := ⟨(scan input).getD #[]⟩

end ParserProofs.Runtime.CompactMetadataStrings
