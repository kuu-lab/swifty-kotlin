import ParserProofs.ManifestWrap

/-!
FFI wrapper for the manifest wrapping.

Input words: `[count, byte0, byte1, ..., hasMain]`.
Output words: `[length, byte0, byte1, ...]` — the full manifest bytes.
-/
namespace ParserProofs.Runtime.ManifestWrapFFI

open ParserProofs

@[extern "kswiftk_lean_manifest_wrap_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_manifest_wrap_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_manifest_wrap_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 2 then
    return failure
  let count := (readWord context 0).toNat
  if inputCount < UInt64.ofNat (2 + count) then
    return failure
  let hasMain := (readWord context (UInt64.ofNat (1 + count))).toNat != 0
  let mut bytes : List Nat := []
  for i in [0:count] do
    bytes := (readWord context (UInt64.ofNat (1 + i))).toNat :: bytes
  let manifest := mwManifest bytes.reverse hasMain
  writeWord context (UInt64.ofNat manifest.length)
  for b in manifest do
    writeWord context (UInt64.ofNat b)
  return UInt64.ofNat (1 + manifest.length)

end ParserProofs.Runtime.ManifestWrapFFI
