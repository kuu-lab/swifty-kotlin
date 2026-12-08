import ParserProofs.ManifestWrap

set_option warningAsError true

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

private def buildManifestFast (bytes : Array Nat) (hasMain : Bool) : Array Nat := Id.run do
  let mut out : Array Nat := mwVersionHeader.toArray
  if hasMain && !bytes.isEmpty then
    let total := bytes.size
    let mut offset : Nat := 0
    while offset < total do
      let isFirst := offset == 0
      let take := if isFirst then 70 else 69
      let chunkEnd := min total (offset + take)
      if !isFirst then
        out := out.push 32
      for i in [offset:chunkEnd] do
        out := out.push bytes[i]!
      out := out.push 13
      out := out.push 10
      offset := chunkEnd
  out := out.push 13
  out := out.push 10
  return out

@[export kswiftk_lean_manifest_wrap_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 2 then
    return failure
  let count := (readWord context 0).toNat
  if inputCount < UInt64.ofNat (2 + count) then
    return failure
  let hasMain := (readWord context (UInt64.ofNat (1 + count))).toNat != 0
  let mut bytes : Array Nat := Array.mkEmpty count
  for i in [0:count] do
    bytes := bytes.push (readWord context (UInt64.ofNat (1 + i))).toNat
  let manifest := buildManifestFast bytes hasMain
  writeWord context (UInt64.ofNat manifest.size)
  for b in manifest do
    writeWord context (UInt64.ofNat b)
  return UInt64.ofNat (1 + manifest.size)

end ParserProofs.Runtime.ManifestWrapFFI
