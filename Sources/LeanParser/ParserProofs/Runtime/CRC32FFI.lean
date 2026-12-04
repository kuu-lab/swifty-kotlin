import ParserProofs.CRC32

/-!
FFI wrapper for CRC-32.

Input words: `[count, byte0, byte1, ...]`.
Output words: `[checksum]`.
-/
namespace ParserProofs.Runtime.CRC32FFI

open ParserProofs

@[extern "kswiftk_lean_crc32_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_crc32_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_crc32_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 1 then
    return failure
  let count := (readWord context 0).toNat
  if inputCount < UInt64.ofNat (1 + count) then
    return failure
  let mut bytes : List UInt8 := []
  for i in [0:count] do
    bytes := UInt8.ofNat ((readWord context (UInt64.ofNat (1 + i))).toNat % 256) :: bytes
  writeWord context (crc32 bytes.reverse).toUInt64
  return 1

/-- Chunked continuation entry point.
    Input words: `[state, count, byte0, ...]` where `state` is the running
    pre-complement CRC state. Output words: `[newState]`. -/
@[export kswiftk_lean_crc32_continue]
def continueChunk (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 2 then
    return failure
  let state := (readWord context 0).toUInt32
  let count := (readWord context 1).toNat
  if inputCount < UInt64.ofNat (2 + count) then
    return failure
  let mut bytes : List UInt8 := []
  for i in [0:count] do
    bytes := UInt8.ofNat ((readWord context (UInt64.ofNat (2 + i))).toNat % 256) :: bytes
  writeWord context (crc32Update state bytes.reverse).toUInt64
  return 1

end ParserProofs.Runtime.CRC32FFI
