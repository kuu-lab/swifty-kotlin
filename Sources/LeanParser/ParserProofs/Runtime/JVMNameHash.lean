/-
Record-shaped JVM value-class method-name hash suffix for the generated scan
binding. Input words `[byteCount, byte0, ...]`; the seven ASCII suffix bytes
are emitted in the trailing array. Malformed input reports valid = 0.
-/
import ParserProofs.JVMNameHash

namespace ParserProofs.Runtime.JVMNameHash

open ParserProofs.JVMNameHash

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  bytes : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  let values := input.words.toList
  if input.words.size < 1 then
    ⟨0, #[]⟩
  else
    let count := (values.getD 0 0).toNat
    if input.words.size < 1 + count then
      ⟨0, #[]⟩
    else
      let bytes := (List.range count).map fun i =>
        UInt8.ofNat ((values.getD (1 + i) 0).toNat % 256)
      let suffix := jhSuffix bytes
      if suffix.length != 7 then
        ⟨0, #[]⟩
      else
        ⟨1, (suffix.map fun byte => byte.toNat.toUInt64).toArray⟩

end ParserProofs.Runtime.JVMNameHash
