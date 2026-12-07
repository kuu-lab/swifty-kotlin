import ParserProofs.CRC32

namespace ParserProofs.Runtime.CRC32FFI

@[extern "kswiftk_lean_crc32_read_byte"]
opaque readByte (context : USize) (index : USize) : UInt8

@[export kswiftk_lean_crc32_resume]
def resume (context count : USize) (checksum : UInt32) : UInt32 :=
  crc32ResumeFrom (fun index => readByte context index.toUSize) count.toNat checksum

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
