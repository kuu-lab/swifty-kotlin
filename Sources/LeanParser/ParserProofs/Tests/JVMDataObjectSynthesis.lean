import ParserProofs.Runtime.JVMDataObjectSynthesis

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
