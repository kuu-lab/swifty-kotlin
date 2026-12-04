import ParserProofs.JVMBytecodeLength

namespace ParserProofs.Runtime.JVMBytecodeLength

structure ScanInput where
  bytes : ByteArray
  pc : UInt64

structure ScanResult where
  words : Array UInt64

def run (input : ScanInput) : ScanResult :=
  match ParserProofs.JVMBytecodeLength.lengthOf input.bytes.toList input.pc.toNat with
  | some length => ⟨#[1, UInt64.ofNat length]⟩
  | none => ⟨#[0]⟩

end ParserProofs.Runtime.JVMBytecodeLength
