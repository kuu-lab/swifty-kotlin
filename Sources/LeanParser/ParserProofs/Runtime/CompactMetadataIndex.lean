/-
Record-shaped compact metadata index scan for the generated scan binding.
Input words are the bytes of one compact v3 metadata index. A successful
result emits the record/string counts, table/body starts, and the flattened
string ranges in the trailing array; malformed input reports valid = 0.
-/
import ParserProofs.CompactMetadataIndex

namespace ParserProofs.Runtime.CompactMetadataIndex

open ParserProofs.CompactMetadataIndex

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  recordCount : UInt64
  stringCount : UInt64
  tableStart : UInt64
  bodyStart : UInt64
  stringRanges : Array UInt64

private def rangeWordsRev : List StringRange → List UInt64 → List UInt64
  | [], acc => acc.reverse
  | range :: rest, acc =>
    rangeWordsRev rest (UInt64.ofNat range.finish :: UInt64.ofNat range.start :: acc)

private def rangeWords (ranges : List StringRange) : List UInt64 :=
  rangeWordsRev ranges []

-- @describe word
def run (input : Input) : Result :=
  let scanInput : ParserProofs.CompactMetadataIndex.Input :=
    ⟨input.words.size, fun index => (input.words.getD index 0).toNat⟩
  match scan scanInput with
  | some result =>
    ⟨1, UInt64.ofNat result.recordCount, UInt64.ofNat result.stringCount,
      UInt64.ofNat result.tableStart, UInt64.ofNat result.bodyStart,
      (rangeWords result.stringRanges).toArray⟩
  | none =>
    ⟨0, 0, 0, 0, 0, #[]⟩

end ParserProofs.Runtime.CompactMetadataIndex
