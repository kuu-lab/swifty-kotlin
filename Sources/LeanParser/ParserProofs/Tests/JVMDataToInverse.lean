import ParserProofs.Runtime.JVMCodegenPlansRuntime

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Tests.JVMDataObjectSynthesis

open ParserProofs.JVMDataObjectSynthesis
open ParserProofs.Runtime.JVMDataObjectSynthesis (run)

private def shadowed : Array Nominal :=
  #[⟨[], [1]⟩, ⟨[(0, false), (0, true), (1, true)], [2]⟩, ⟨[(0, true)], []⟩]

example : shouldSynthesize 0 shadowed = true := by native_decide
example : shouldSynthesize 1 shadowed = false := by native_decide

private def diamond : Array Nominal :=
  #[⟨[(2, true)], [1, 2]⟩, ⟨[(0, false)], [3]⟩, ⟨[], [3]⟩, ⟨[(0, true)], [0]⟩]

example : shouldSynthesize 0 diamond = false := by native_decide
example : shouldSynthesize 1 diamond = true := by native_decide
example : shouldSynthesize 2 diamond = false := by native_decide

example : (run ⟨#[2, 0, 1, 1, 1, 3, 1, 0]⟩).mask = 5 := by native_decide
example : (run ⟨#[1, 0, 1, 1]⟩).valid = false := by native_decide

end ParserProofs.Tests.JVMDataObjectSynthesis
end

section
namespace ParserProofs.Runtime.JVMInverseBranch

theorem accepted_iff (op : UInt8) :
    inverseOpcode op ≠ 0 ↔ 0x99 ≤ op ∧ op ≤ 0xA6 := by
  grind [inverseOpcode]

theorem inverse_pair (op : UInt8) (lo : 0x99 ≤ op) (hi : op ≤ 0xA6) :
    inverseOpcode (inverseOpcode op) = op ∧ inverseOpcode op ≠ op := by
  grind [inverseOpcode]

end ParserProofs.Runtime.JVMInverseBranch
end
