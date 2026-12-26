import BackendProofs.WasmRuntimeShimPlanning

namespace ParserProofs.Runtime.WasmExportSelection

open ParserProofs.WasmExportSelection

-- ASCII graphemes use their scalar value. For non-ASCII graphemes, the host
-- supplies the Swift Unicode letter/number classification and canonical ID,
-- or zero for other graphemes. The maximum word terminates each candidate.
structure ScanInput where
  tokens : Array UInt64
  isWasi : UInt8
  hasEntry : UInt8

-- The words contain the two ASCII names, then each function position followed
-- by its sanitized tokens (one for every original grapheme).
structure ScanResult where
  entryLength : UInt8
  memoryLength : UInt8
  words : Array UInt64

private def readCandidates (tokens : Array UInt64) : List FunctionExport := Id.run do
  let mut candidates := #[]
  let mut name : Name := []
  for token in tokens do
    if token == 0xffffffffffffffff then
      candidates := candidates.push { position := candidates.size, name := name.reverse }
      name := []
    else
      name := token :: name
  return candidates.toList

-- @describe word
def run (input : ScanInput) : ScanResult := Id.run do
  let entry := entryKind (input.isWasi != 0) (input.hasEntry != 0)
  let entryName := entry.name.getD []
  let functions := select (reserved entry) (readCandidates input.tokens)
  let mut words := #[]
  for word in entryName do
    words := words.push word
  for word in memoryName do
    words := words.push word
  for fn in functions do
    words := words.push (UInt64.ofNat fn.position)
    for word in fn.name do
      words := words.push word
  return ⟨entryName.length.toUInt8, memoryName.length.toUInt8, words⟩

end ParserProofs.Runtime.WasmExportSelection
