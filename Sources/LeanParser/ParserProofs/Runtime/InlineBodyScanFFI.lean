import ParserProofs.InlineBodyScan

/-!
FFI wrapper for the inline control-flow body scan.

Input words: `[count, flags, word(0), ..., word(count-1)]` where flags is
bit 0 = inBlock, bit 1 = stopElse, bit 2 = stopCF, bit 3 = stopComma.
Output: one word — consumed token count.
-/
namespace ParserProofs.Runtime.InlineBodyScanFFI

open ParserProofs

@[extern "kswiftk_lean_inline_body_scan_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_inline_body_scan_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_inline_body_scan_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 2 then
    return failure
  let count := (readWord context 0).toNat
  let flags := (readWord context 1).toNat
  if inputCount < UInt64.ofNat (2 + count) then
    return failure
  let params : IBSParams := {
    inBlock := flags % 2 == 1
    stopElse := (flags / 2) % 2 == 1
    stopCF := (flags / 4) % 2 == 1
    stopComma := (flags / 8) % 2 == 1
  }
  let mut words : List Nat := []
  for i in [0:count] do
    words := (readWord context (UInt64.ofNat (2 + i))).toNat :: words
  let consumed := ibsScan params words.reverse
  writeWord context (UInt64.ofNat consumed)
  return 1

end ParserProofs.Runtime.InlineBodyScanFFI
