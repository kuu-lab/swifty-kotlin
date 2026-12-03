import ParserProofs.BlockCommentScan

/-!
FFI wrapper for the nested block comment scan.

Input words: `[count, byte(0), ..., byte(count-1)]` — raw bytes of the comment
body starting just after the opening `/*`.
Output words: `[terminated, consumed]`.
-/
namespace ParserProofs.Runtime.BlockCommentScanFFI

open ParserProofs

@[extern "kswiftk_lean_block_comment_scan_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_block_comment_scan_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_block_comment_scan_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 1 then
    return failure
  let count := (readWord context 0).toNat
  if inputCount < UInt64.ofNat (1 + count) then
    return failure
  let mut bytes : List UInt8 := []
  for i in [0:count] do
    let w := readWord context (UInt64.ofNat (1 + i))
    bytes := UInt8.ofNat (w.toNat % 256) :: bytes
  let outcome := bcScanBody bytes.reverse
  writeWord context (if outcome.terminated then 1 else 0)
  writeWord context (UInt64.ofNat outcome.consumed)
  return 2

end ParserProofs.Runtime.BlockCommentScanFFI
