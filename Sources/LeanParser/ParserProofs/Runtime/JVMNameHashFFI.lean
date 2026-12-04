import ParserProofs.JVMNameHash

/-!
FFI wrapper for JVM value-class method-name hash suffixes.

Input words: `[byteCount, byte0, byte1, ...]`.
Output words: `[7, ascii0, ..., ascii6]`.
-/
namespace ParserProofs.Runtime.JVMNameHashFFI

open ParserProofs.JVMNameHash

@[extern "kswiftk_lean_jvm_name_hash_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_jvm_name_hash_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_jvm_name_hash_compute]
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
  let suffix := jhSuffix bytes.reverse
  if suffix.length != 7 then
    return failure
  writeWord context 7
  for byte in suffix do
    writeWord context byte.toNat.toUInt64
  return 8

end ParserProofs.Runtime.JVMNameHashFFI
