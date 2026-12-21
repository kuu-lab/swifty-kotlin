import ParserProofs.Runtime.JVMAnnotationToTailrec

namespace ParserProofs.Tests.JVMSerializerDefaultsExamples

open ParserProofs.Runtime.JVMSerializerDefaults

example : run ⟨13, 1, 11, false, 0⟩ = ⟨9, true, 11, 0⟩ := by decide
example : run ⟨13, 0, 11, false, 0⟩ = ⟨0, false, 0, 0⟩ := by decide
example : run ⟨10, 0, 0, false, 0⟩ = ⟨0, false, 0, 0⟩ := by decide
example : run ⟨3, 0, 5, false, 0x7fffffff⟩ = ⟨5, false, 5, 0x7fffffff⟩ := by decide
example : run ⟨3, 0, 5, false, 0x80000000⟩ = ⟨0, false, 0, 0⟩ := by decide
example : run ⟨3, 0, 5, true, 0x80000000⟩ = ⟨5, false, 5, 0xffffffff80000000⟩ := by decide
example : run ⟨3, 0, 5, true, 0x80000001⟩ = ⟨0, false, 0, 0⟩ := by decide
example : run ⟨4, 0, 6, true, 0x8000000000000000⟩ = ⟨6, false, 6, 0x8000000000000000⟩ := by decide
example : run ⟨5, 0, 7, true, 0⟩ = ⟨7, false, 7, 0x80000000⟩ := by decide
example : run ⟨6, 0, 8, true, 0⟩ = ⟨8, false, 8, 0x8000000000000000⟩ := by decide
example : run ⟨13, 0, 9, true, 0⟩ = ⟨0, false, 0, 0⟩ := by decide

end ParserProofs.Tests.JVMSerializerDefaultsExamples
