namespace ParserProofs.Runtime.JVMInverseBranch

structure Input where
  opcode : UInt8

structure Result where
  inverse : UInt8

def inverseOpcode (op : UInt8) : UInt8 :=
  if 0x99 ≤ op ∧ op ≤ 0xA6 then
    if op &&& 1 = 1 then op + 1 else op - 1
  else 0

-- @describe scalar
def run (input : Input) : Result := ⟨inverseOpcode input.opcode⟩

end ParserProofs.Runtime.JVMInverseBranch
