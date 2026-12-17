import ParserProofs.JVMConstantToReified

namespace ParserProofs.Runtime.JVMJarRecords

open ParserProofs.JVMJarRecords

structure ScanInput where
  entries : Array UInt64

structure ScanResult where
  fits : Bool
  packedRecords : Array UInt64

private def decode (words : Array UInt64) : Option (List Entry) := do
  if words.size % 3 != 0 || words.size / 3 > 0xffff then failure
  let mut entries := []
  for i in [0:words.size / 3] do
    let crc := words[3 * i]!
    let size := words[3 * i + 1]!
    let nameLength := words[3 * i + 2]!
    if crc > 0xffffffff || size > 0xffffffff || nameLength > 0xffff then failure
    entries := ⟨crc.toUInt32, size.toUInt32, nameLength.toUInt16⟩ :: entries
  return entries.reverse

private def appendPacked (words : Array UInt64) (bytes : List UInt8) : Array UInt64 := Id.run do
  let mut words := words
  let mut chunk := bytes
  for _ in [0:(bytes.length + 7) / 8] do
    words := words.push (UInt64.ofNat (readLE (chunk.take 8)))
    chunk := chunk.drop 8
  return words

-- @describe word
def run (input : ScanInput) : ScanResult := Id.run do
  let some entries := decode input.entries | return ⟨false, #[]⟩
  let some layout := plan entries | return ⟨false, #[]⟩
  let mut records := Array.emptyWithCapacity (10 * entries.length + 3)
  for (entry, offset) in layout.placements do
    records := appendPacked records (localHeader entry ++ centralHeader entry offset)
  records := appendPacked records (endRecord entries.length layout.directorySize layout.directoryOffset)
  return ⟨true, records⟩

end ParserProofs.Runtime.JVMJarRecords
