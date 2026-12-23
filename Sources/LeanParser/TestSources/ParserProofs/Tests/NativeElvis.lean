import ParserProofs.Runtime.NativeNullableLoweringRuntime

open ParserProofs.Runtime.NativeElvis

example : run ⟨0, 0, 0⟩ = ⟨0, 0, 0⟩ := by decide
example : run ⟨0, 0, 1⟩ = ⟨1, 1, 1⟩ := by decide
example : run ⟨0, 1, 0⟩ = ⟨0, 2, 0⟩ := by decide
example : run ⟨0, 1, 1⟩ = ⟨1, 0, 1⟩ := by decide
example : run ⟨1, 0, 0⟩ = ⟨2, 0, 0⟩ := by decide
example : run ⟨1, 0, 1⟩ = ⟨0, 1, 1⟩ := by decide
example : run ⟨1, 1, 0⟩ = ⟨2, 2, 0⟩ := by decide
example : run ⟨1, 1, 1⟩ = ⟨0, 0, 1⟩ := by decide
