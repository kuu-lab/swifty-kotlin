import ParserProofs.Runtime.JVMCodegenPlansRuntime

namespace ParserProofs.Runtime.JVMInverseBranch

theorem accepted_iff (op : UInt8) :
    inverseOpcode op ≠ 0 ↔ 0x99 ≤ op ∧ op ≤ 0xA6 := by
  grind [inverseOpcode]

theorem inverse_pair (op : UInt8) (lo : 0x99 ≤ op) (hi : op ≤ 0xA6) :
    inverseOpcode (inverseOpcode op) = op ∧ inverseOpcode op ≠ op := by
  grind [inverseOpcode]

end ParserProofs.Runtime.JVMInverseBranch
