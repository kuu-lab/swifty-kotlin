import ParserProofs.JVMConstantToReified

namespace ParserProofs.Runtime.JVMConstantPoolScan

structure ScanInput where
  bytes : ByteArray
  start : UInt64

structure ScanResult where
  endOffset : UInt64
  sizes : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match ParserProofs.JVMConstantPoolScan.scan input.bytes input.start.toNat with
  | none => ⟨0, #[]⟩
  | some (endOffset, sizes) => ⟨endOffset.toUInt64, sizes.map Nat.toUInt64⟩

end ParserProofs.Runtime.JVMConstantPoolScan
