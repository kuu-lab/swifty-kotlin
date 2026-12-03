import ParserProofs.ForHeaderBoundary

/-!
FFI wrapper for the `for` header boundary scan.
Input: `[count, word(0), ..., word(count-1)]`.
Output: `[stopCode, stopOffset, commaCount, commaOffset...]` where stopCode is
0 for EOF, 1 for outer `in`, and 2 for outer `)`.
-/
namespace ParserProofs.Runtime.ForHeaderBoundaryFFI

open ParserProofs

@[extern "kswiftk_lean_for_header_boundary_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_for_header_boundary_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_for_header_boundary_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 1 then
    return failure
  let count := (readWord context 0).toNat
  if inputCount < UInt64.ofNat (1 + count) then
    return failure
  let mut words : List Nat := []
  for i in [0:count] do
    words := (readWord context (UInt64.ofNat (1 + i))).toNat :: words
  let result := fhScanForHeaderBoundary words.reverse
  writeWord context (match result.stop with | .eof => 0 | .inKeyword => 1 | .rparen => 2)
  writeWord context (UInt64.ofNat result.stopOffset)
  writeWord context (UInt64.ofNat result.commaOffsets.length)
  for comma in result.commaOffsets do
    writeWord context (UInt64.ofNat comma)
  return UInt64.ofNat (3 + result.commaOffsets.length)

end ParserProofs.Runtime.ForHeaderBoundaryFFI
