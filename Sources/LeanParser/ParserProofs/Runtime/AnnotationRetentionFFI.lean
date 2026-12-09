import ParserProofs.AnnotationRetention
import ParserProofs.Runtime.LeanBatch

namespace ParserProofs.Runtime.AnnotationRetentionFFI

open ParserProofs.AnnotationRetention
open ParserProofs.Runtime.LeanBatch

private def readSpelling (context : USize) (offset size : Nat) : IO (Spelling × Nat) := do
  let count := (← read context offset.toUSize).toNat
  let start := offset + 1
  let endOffset := start + count
  if endOffset > size then throw (IO.userError "invalid retention spelling length")
  let mut chars := #[]
  for index in [start:endOffset] do
    let word ← read context index.toUSize
    chars := chars.push word.toUInt32
  return (chars.toList, endOffset)

-- Input: the argument spelling, an import count, and each visible name and path.
-- A spelling is its scalar count and scalar words (flags: 0x200000 protects
-- punctuation within graphemes, 0x400000 marks Foundation whitespace).
-- Output: retention kind, prefix length through the first '=', and replacement bytes.
@[export kswiftk_lean_annotation_retention_compute]
def run (context count : USize) : IO Unit := do
  let size := count.toNat
  let (argument, afterArgument) ← readSpelling context 0 size
  let importCount := (← read context afterArgument.toUSize).toNat
  let mut offset := afterArgument + 1
  let mut imports := #[]
  for _ in [:importCount] do
    let (visibleName, afterName) ← readSpelling context offset size
    let pathCount := (← read context afterName.toUSize).toNat
    offset := afterName + 1
    let mut path := #[]
    for _ in [:pathCount] do
      let (component, nextOffset) ← readSpelling context offset size
      path := path.push component
      offset := nextOffset
    imports := imports.push (EntryImport.mk visibleName path.toList)
  if offset != size then throw (IO.userError "unexpected retention input")
  let result := decide argument imports.toList
  let kind := match result.kind with
    | .runtime => 0
    | .source => 1
    | .binary => 2
  append context kind
  append context (UInt64.ofNat result.prefixLength)
  if let some replacement := result.replacement then
    for byte in replacement.toUTF8 do
      append context byte.toUInt64

end ParserProofs.Runtime.AnnotationRetentionFFI
