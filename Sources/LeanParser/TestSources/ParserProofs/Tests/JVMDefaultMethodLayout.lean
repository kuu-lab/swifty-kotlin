import ParserProofs.Runtime.JVMDefaultMethodPlanningRuntime

namespace ParserProofs.Runtime.JVMDefaultMethodLayout

example : (run ⟨31, 33, 31, true, false⟩).markerIndex = 33 := by decide
example : (run ⟨32, 34, 32, true, false⟩).markerIndex = 34 := by decide
example : (run ⟨33, 35, 33, true, false⟩).markerIndex = 36 := by decide
example : (run ⟨33, 35, 33, true, false⟩).parameterStart = 1 := by decide
example : (run ⟨33, 35, 33, true, false⟩).maskStart = 34 := by decide

example : (run ⟨125, 249, 125, true, false⟩).valid = true := by decide
example : (run ⟨125, 250, 125, true, false⟩).valid = false := by decide
example : (run ⟨125, 249, 125, true, true⟩).valid = false := by decide
example : (run ⟨125, 249, 125, false, true⟩).valid = true := by decide

end ParserProofs.Runtime.JVMDefaultMethodLayout
