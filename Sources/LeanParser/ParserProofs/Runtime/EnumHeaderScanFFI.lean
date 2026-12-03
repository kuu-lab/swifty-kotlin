import ParserProofs.EnumHeaderScan

/-!
FFI wrapper for the enum header tail scan.

Input words: `[count, tokenWord(0), ..., tokenWord(count-1)]`.
Output words: `[found, index]` — found 1 = bodyFound, 0 = noBody.
-/
namespace ParserProofs.Runtime.EnumHeaderScanFFI

open ParserProofs

@[extern "kswiftk_lean_enum_header_scan_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_enum_header_scan_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_enum_header_scan_compute]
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
  let outcome := ehScanHeader words.reverse
  match outcome with
  | .bodyFound index =>
      writeWord context 1
      writeWord context (UInt64.ofNat index)
  | .noBody index =>
      writeWord context 0
      writeWord context (UInt64.ofNat index)
  return 2

end ParserProofs.Runtime.EnumHeaderScanFFI
