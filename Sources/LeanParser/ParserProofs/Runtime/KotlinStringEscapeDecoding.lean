import ParserProofs.KotlinStringEscapeDecoding

set_option warningAsError true

namespace ParserProofs.Runtime.KotlinStringEscapeDecoding

structure ScanInput where
  graphemes : ByteArray

structure ScanResult where
  edits : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult := Id.run do
  let edits := ParserProofs.KotlinStringEscapeDecoding.decode input.graphemes
  let mut words := Array.emptyWithCapacity (3 * edits.size)
  for edit in edits do
    words := ((words.push edit.start.toUInt64).push edit.endOffset.toUInt64).push
      (edit.scalar.getD 0x110000).toUInt64
  return ⟨words⟩

end ParserProofs.Runtime.KotlinStringEscapeDecoding
