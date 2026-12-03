import ParserProofs.ObjectAccessorScan

/-!
FFI wrapper for the object-literal accessor start scan.

Input words: `[count, startIdx, allowIncomplete, tokenWord(0), ...]`.
Output words: `[accessorIndex]` (1-based, 0 = none).
-/
namespace ParserProofs.Runtime.ObjectAccessorScanFFI

open ParserProofs

@[extern "kswiftk_lean_object_accessor_scan_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_object_accessor_scan_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_object_accessor_scan_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 3 then
    return failure
  let count := (readWord context 0).toNat
  let startIdx := (readWord context 1).toNat
  let allowIncomplete := (readWord context 2).toNat != 0
  if inputCount < UInt64.ofNat (3 + count) then
    return failure
  let mut tokens : List Nat := []
  for i in [0:count] do
    tokens := (readWord context (UInt64.ofNat (3 + i))).toNat :: tokens
  let result := oaScan tokens.reverse startIdx allowIncomplete
  writeWord context (UInt64.ofNat result)
  return 1

end ParserProofs.Runtime.ObjectAccessorScanFFI
