import ParserProofs.JVMReifiedBody

namespace ParserProofs.Runtime.JVMInstructionLengthScan

structure Input where
  code : Array UInt64
  pc : UInt64
  codeSize : UInt64

structure Result where
  length : UInt64

-- @describe word
def run (input : Input) : Result :=
  let pc := input.pc.toNat
  let inst := ParserProofs.JVMReifiedBody.instructionWithLimit input.code pc input.codeSize.toNat
  ⟨((inst.map fun inst => inst.endPC - pc).getD 0).toUInt64⟩

end ParserProofs.Runtime.JVMInstructionLengthScan
