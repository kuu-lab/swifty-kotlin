import ParserProofs.DoBodyScan

/-!
FFI wrapper for the brace-less do-body scan.

Input words: `[count, word(0), ..., word(count-1)]`.
Output: one word — the number of tokens consumed by the body.
-/
namespace ParserProofs.Runtime.DoBodyScanFFI

open ParserProofs

@[extern "kswiftk_lean_do_body_scan_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_do_body_scan_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_do_body_scan_compute]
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
  let consumed := dbsScanBody words.reverse
  writeWord context (UInt64.ofNat consumed)
  return 1

end ParserProofs.Runtime.DoBodyScanFFI
