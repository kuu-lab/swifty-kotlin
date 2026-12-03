import ParserProofs.ContextParamsScan

/-!
FFI wrapper for the context function type parameter scan.

Input words: `[count, tokenClass(0), ..., tokenClass(count-1)]`.
Output words: `[status, commaCount, comma(0), ..., closeIdx]` where status is
1 for success and 0 for failure.
-/
namespace ParserProofs.Runtime.ContextParamsScanFFI

open ParserProofs

@[extern "kswiftk_lean_context_params_scan_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_context_params_scan_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_context_params_scan_compute]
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
  match cpScan tokens.reverse with
  | .failure =>
    writeWord context 0
    return 1
  | .success commas closeIdx =>
    writeWord context 1
    writeWord context (UInt64.ofNat commas.length)
    for c in commas do
      writeWord context (UInt64.ofNat c)
    writeWord context (UInt64.ofNat closeIdx)
    return UInt64.ofNat (3 + commas.length)

end ParserProofs.Runtime.ContextParamsScanFFI
