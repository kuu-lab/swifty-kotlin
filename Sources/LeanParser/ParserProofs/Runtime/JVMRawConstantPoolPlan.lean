import ParserProofs.JVMConstantToReified

namespace ParserProofs.Runtime.JVMRawConstantPoolPlan

open ParserProofs.JVMRawConstantPool

structure Input where
  prefixes : Array UInt64

structure Result where
  dataOffset : UInt8
  references : Array UInt64

-- Bits 48–55 hold the result tag; the lower three u2 fields hold the resolved indices.
def lookup (pool : Array UInt64) (index : Nat) : UInt64 := Id.run do
  let some header := entry pool index | return 0
  let kind := tag header
  let text := match kind with
    | 1 => utf8 pool index
    | 7 => indirectUTF8 pool index 7
    | 8 => indirectUTF8 pool index 8
    | _ => none
  if let some target := text then
    return (kind.toUInt64 <<< 48) ||| target.toUInt64
  if let some target := member pool index then
    return ((9 : UInt64) <<< 48) ||| (target.owner.toUInt64 <<< 32) |||
      (target.name.toUInt64 <<< 16) ||| target.descriptor.toUInt64
  return 0

-- @describe word
def run (input : Input) : Result :=
  ⟨utf8DataOffset, (Array.range input.prefixes.size).map (lookup input.prefixes)⟩

end ParserProofs.Runtime.JVMRawConstantPoolPlan
