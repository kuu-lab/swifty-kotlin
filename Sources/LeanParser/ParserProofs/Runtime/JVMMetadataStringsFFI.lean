import ParserProofs.JVMMetadataStrings

namespace ParserProofs.Runtime.JVMMetadataStringsFFI

open ParserProofs.JVMMetadataStrings

private def readRaw (input : Array Nat) (count : Nat) : Option (Array (Array UInt16) × Nat) := do
  let mut offset := 2
  let mut strings := #[]
  for _ in [:count] do
    let length ← input[offset]?
    let endOffset := offset + 1 + length
    if input.size < endOffset then return ← none
    let units := (input.extract (offset + 1) endOffset).map UInt16.ofNat
    strings := strings.push units
    offset := endOffset
  return (strings, offset)

private def optional : Nat → Option Nat
  | 0 => none
  | n + 1 => some n

private def readRecords (input : Array Nat) (start count : Nat) : Option (List Record) := do
  let mut offset := start
  let mut records := []
  for _ in [:count] do
    let literalLength ← optional <$> input[offset + 7]?
    let literalStart := offset + 8
    let endOffset := literalStart + literalLength.getD 0
    if input.size < endOffset then return ← none
    let record : Record := {
      count := input[offset]!
      predefined := optional input[offset + 1]!
      operation := input[offset + 2]!
      substring := Prod.mk <$> optional input[offset + 3]! <*> optional input[offset + 4]!
      replacement := Prod.mk <$> optional input[offset + 5]! <*> optional input[offset + 6]!
      literal := literalLength.map fun _ => ⟨(input.extract literalStart endOffset).map UInt8.ofNat⟩
    }
    records := record :: records
    offset := endOffset
  if offset != input.size then none else some records.reverse

-- Input: d2 count, record count, length-prefixed UTF-16 d2 strings, and records.
-- Records carry range, predefined index, operation, substring and replacement pairs,
-- and a length-prefixed UTF-8 literal. Optional words are biased by one so zero means absent.
-- Output: a flag and a length-prefixed UTF-16 string per resolved name.
@[export kswiftk_lean_jvm_metadata_strings_compute]
def compute (input : Array Nat) : Option (Array Nat) := do
  let rawCount ← input[0]?
  let recordCount ← input[1]?
  let (strings, offset) ← readRaw input rawCount
  let records ← readRecords input offset recordCount
  let names ← resolve strings records
  return names.foldl (fun words name =>
    name.units.foldl (fun output unit => output.push unit.toNat)
      ((words.push (if name.replaceNestedSeparator then 1 else 0)).push name.units.size)
  ) #[]

end ParserProofs.Runtime.JVMMetadataStringsFFI
