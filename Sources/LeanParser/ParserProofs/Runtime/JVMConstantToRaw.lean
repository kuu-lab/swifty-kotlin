import BackendProofs.JVMConstantToReified
import ParserProofs.JVMConstantEntry
import ParserProofs.Runtime.DescriptionTransport

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.JVMConstantPoolScan

structure ScanInput where
  bytes : ByteArray
  start : UInt64

structure ScanResult where
  endOffset : UInt64
  sizes : Array UInt64

-- @describe word ParserProofs.Runtime.JVMConstantPoolScan.run
def run (input : ScanInput) : ScanResult :=
  match ParserProofs.JVMConstantPoolScan.scan input.bytes input.start.toNat with
  | none => ⟨0, #[]⟩
  | some (endOffset, sizes) => ⟨endOffset.toUInt64, sizes.map Nat.toUInt64⟩

end ParserProofs.Runtime.JVMConstantPoolScan
end

section
namespace ParserProofs.Runtime.JVMJarRecords

open ParserProofs.JVMJarRecords

structure ScanInput where
  entries : Array UInt64

structure ScanResult where
  fits : Bool
  packedRecords : Array UInt64

private def decode (words : Array UInt64) : Option (List Entry) := do
  if words.size % 3 != 0 || words.size / 3 > 0xffff then failure
  let mut entries := []
  for i in [0:words.size / 3] do
    let crc := words[3 * i]!
    let size := words[3 * i + 1]!
    let nameLength := words[3 * i + 2]!
    if crc > 0xffffffff || size > 0xffffffff || nameLength > 0xffff then failure
    entries := ⟨crc.toUInt32, size.toUInt32, nameLength.toUInt16⟩ :: entries
  return entries.reverse

-- @describe word ParserProofs.Runtime.JVMJarRecords.run
def run (input : ScanInput) : ScanResult := Id.run do
  let some entries := decode input.entries | return ⟨false, #[]⟩
  let some layout := plan entries | return ⟨false, #[]⟩
  let mut records := Array.emptyWithCapacity (10 * entries.length + 3)
  for (entry, offset) in layout.placements do
    records := DescriptionTransport.appendPacked records
      (localHeader entry ++ centralHeader entry offset).toByteArray
  records := DescriptionTransport.appendPacked records
    (endRecord entries.length layout.directorySize layout.directoryOffset).toByteArray
  return ⟨true, records⟩

end ParserProofs.Runtime.JVMJarRecords
end

section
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

-- @describe word ParserProofs.Runtime.JVMRawConstantPoolPlan.run
def run (input : Input) : Result :=
  ⟨utf8DataOffset, (Array.range input.prefixes.size).map (lookup input.prefixes)⟩

end ParserProofs.Runtime.JVMRawConstantPoolPlan
end

section
namespace ParserProofs.Runtime.JVMConstantEntry

open ParserProofs.JVMConstantEntry

structure Input where
  kind : UInt8
  bits : UInt64

-- @describe word ParserProofs.Runtime.JVMConstantEntry.run
def run (input : Input) : Entry :=
  match input.kind with
  | 1 => encode (.int input.bits.toUInt32)
  | 2 => encode (.float input.bits.toUInt32)
  | 3 => encode (.long input.bits)
  | 4 => encode (.double input.bits)
  | 5 => encode (.boolean (input.bits != 0))
  | 6 => encode (.string input.bits.toUInt16)
  | _ => ⟨0, 0, 0⟩

end ParserProofs.Runtime.JVMConstantEntry
end
