import ParserProofs.CompactMetadataIndex

set_option warningAsError true

namespace ParserProofs.Runtime.CompactMetadataIndexFFI

open ParserProofs.CompactMetadataIndex

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

private def rangeWords : List StringRange → List UInt64
  | [] => []
  | range :: rest =>
    UInt64.ofNat range.start :: UInt64.ofNat range.finish :: rangeWords rest

/-- Input words are the bytes of one compact v3 metadata index. A successful
    result is `[0, recordCount, stringCount, tableStart, bodyStart, start0, end0, ...]`;
    malformed input is `[1]`. -/
@[export kswiftk_lean_compact_metadata_index_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let input : Input := ⟨inputCount.toNat, fun index => (readInput context (UInt64.ofNat index)).toNat⟩
  match scan input with
  | some result =>
    writeAll context (
      [0, UInt64.ofNat result.recordCount, UInt64.ofNat result.stringCount,
        UInt64.ofNat result.tableStart, UInt64.ofNat result.bodyStart] ++
        rangeWords result.stringRanges)
  | none =>
    writeAll context [1]

end ParserProofs.Runtime.CompactMetadataIndexFFI
