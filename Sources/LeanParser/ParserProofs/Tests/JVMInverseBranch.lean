import ParserProofs.Runtime.JVMCodegenPlansRuntime
import Std.Tactic.BVDecide

namespace ParserProofs.Runtime.JVMInverseBranch

theorem accepted_iff (op : UInt8) :
    inverseOpcode op ≠ 0 ↔ 0x99 ≤ op ∧ op ≤ 0xA6 := by
  unfold inverseOpcode
  bv_decide

theorem inverse_pair (op : UInt8) (lo : 0x99 ≤ op) (hi : op ≤ 0xA6) :
    inverseOpcode (inverseOpcode op) = op ∧ inverseOpcode op ≠ op := by
  unfold inverseOpcode
  bv_decide

end ParserProofs.Runtime.JVMInverseBranch
