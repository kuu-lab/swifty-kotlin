import ParserProofs.StatementRanges

/-!
FFI wrapper for the general statement range scan.

Input words: `[count, tokenWord(0), ..., tokenWord(count-1)]`.
Output words: `[rangeCount, start(0), end(0), ...]`.
-/
namespace ParserProofs.Runtime.StatementRangesFFI

open ParserProofs

@[extern "kswiftk_lean_statement_ranges_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_statement_ranges_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_statement_ranges_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 1 then
    return failure
  let count := (readWord context 0).toNat
  if inputCount < UInt64.ofNat (1 + count) then
    return failure
  let mut tokens : List Nat := []
  for i in [0:count] do
    tokens := (readWord context (UInt64.ofNat (1 + i))).toNat :: tokens
  let ranges := srScan tokens.reverse
  writeWord context (UInt64.ofNat ranges.length)
  for (s, e) in ranges do
    writeWord context (UInt64.ofNat s)
    writeWord context (UInt64.ofNat e)
  return UInt64.ofNat (1 + 2 * ranges.length)

end ParserProofs.Runtime.StatementRangesFFI
