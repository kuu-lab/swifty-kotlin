import ParserProofs.Runtime.JVMDefaultMethodLayout

namespace ParserProofs.Runtime.JVMDefaultMethodLayout

example : (run ⟨31, 33, 31, 1, 0⟩).markerIndex = 33 := by decide
example : (run ⟨32, 34, 32, 1, 0⟩).markerIndex = 34 := by decide
example : (run ⟨33, 35, 33, 1, 0⟩).markerIndex = 36 := by decide
example : (run ⟨33, 35, 33, 1, 0⟩).parameterStart = 1 := by decide
example : (run ⟨33, 35, 33, 1, 0⟩).maskStart = 34 := by decide

example : (run ⟨125, 249, 125, 1, 0⟩).valid = 1 := by decide
example : (run ⟨125, 250, 125, 1, 0⟩).valid = 0 := by decide
example : (run ⟨125, 249, 125, 1, 1⟩).valid = 0 := by decide
example : (run ⟨125, 249, 125, 0, 1⟩).valid = 1 := by decide

end ParserProofs.Runtime.JVMDefaultMethodLayout
