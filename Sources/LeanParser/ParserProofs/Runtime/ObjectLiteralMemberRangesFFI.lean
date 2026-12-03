import ParserProofs.ObjectLiteralMemberRanges

/-!
FFI wrapper for object-literal member range merging.
Input: `[tokenCount, rangeCount, start0, end0, ..., tokenWord0, ...]`.
Output: `[rangeCount, start0, end0, ...]`.
-/
namespace ParserProofs.Runtime.ObjectLiteralMemberRangesFFI

open ParserProofs

@[extern "kswiftk_lean_object_literal_member_ranges_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_object_literal_member_ranges_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

def omReadRanges : List Nat → List OMRange
  | startIndex :: endIndex :: rest =>
    { startIndex := startIndex, endIndex := endIndex } :: omReadRanges rest
  | _ => []

@[export kswiftk_lean_object_literal_member_ranges_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 2 then
    return failure
  let tokenCount := (readWord context 0).toNat
  let rangeCount := (readWord context 1).toNat
  let expected := 2 + rangeCount * 2 + tokenCount
  if inputCount < UInt64.ofNat expected then
    return failure
  let mut rangeWords : List Nat := []
  for i in [0:rangeCount * 2] do
    rangeWords := (readWord context (UInt64.ofNat (2 + i))).toNat :: rangeWords
  let mut tokens : List Nat := []
  for i in [0:tokenCount] do
    tokens := (readWord context (UInt64.ofNat (2 + rangeCount * 2 + i))).toNat :: tokens
  let ranges := omObjectLiteralMemberRanges tokens.reverse (omReadRanges rangeWords.reverse)
  writeWord context (UInt64.ofNat ranges.length)
  for range in ranges do
    writeWord context (UInt64.ofNat range.startIndex)
    writeWord context (UInt64.ofNat range.endIndex)
  return UInt64.ofNat (1 + ranges.length * 2)

end ParserProofs.Runtime.ObjectLiteralMemberRangesFFI
