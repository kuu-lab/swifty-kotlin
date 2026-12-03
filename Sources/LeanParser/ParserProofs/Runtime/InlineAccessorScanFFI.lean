import ParserProofs.InlineAccessorScan

/-!
FFI wrapper for the inline accessor start scan.

Input words: `[count, sibling, tokenClass(0), ..., tokenClass(count-1)]`.
Output words: `[accessorIndex]` (1-based, 0 = none).
-/
namespace ParserProofs.Runtime.InlineAccessorScanFFI

open ParserProofs

@[extern "kswiftk_lean_inline_accessor_scan_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_inline_accessor_scan_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_inline_accessor_scan_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 2 then
    return failure
  let count := (readWord context 0).toNat
  let sibling := (readWord context 1).toNat != 0
  if inputCount < UInt64.ofNat (2 + count) then
    return failure
  let mut tokens : List Nat := []
  for i in [0:count] do
    tokens := (readWord context (UInt64.ofNat (2 + i))).toNat :: tokens
  let result := iaScan tokens.reverse sibling
  writeWord context (UInt64.ofNat result)
  return 1

end ParserProofs.Runtime.InlineAccessorScanFFI
