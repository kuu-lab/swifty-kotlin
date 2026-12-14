import ParserProofs.Runtime.JVMVarargElementSelection
import ParserProofs.Runtime.JVMVarargSpreadPlan

namespace ParserProofs.Tests.JVMVarargElement

open ParserProofs.JVMVarargElement

example : selectAction ⟨true, true, true, true, true⟩ .changed = .specialized := by decide
example : selectAction ⟨true, true, true, true, true⟩ .unchanged = .erased := by decide
example : selectAction ⟨true, true, true, true, true⟩ .unknown = .needsSubstitution := by decide
example : selectAction ⟨false, true, true, true, true⟩ .unknown = .erased := by decide
example : selectAction ⟨true, false, true, true, true⟩ .unknown = .erased := by decide
example : selectAction ⟨true, true, false, true, true⟩ .unknown = .erased := by decide
example : selectAction ⟨true, true, true, false, true⟩ .unknown = .erased := by decide
example : selectAction ⟨true, true, true, true, false⟩ .unknown = .erased := by decide

example : (ParserProofs.Runtime.JVMVarargElementSelection.run
    ⟨1, 1, 1, 1, 1, 1⟩).action = 1 := by decide
example : (ParserProofs.Runtime.JVMVarargElementSelection.run
    ⟨1, 1, 1, 1, 1, 0⟩).action = 0 := by decide
example : (ParserProofs.Runtime.JVMVarargElementSelection.run
    ⟨1, 1, 1, 1, 1, 255⟩).action = 2 := by decide
example : (ParserProofs.Runtime.JVMVarargElementSelection.run
    ⟨1, 0, 1, 1, 1, 255⟩).action = 0 := by decide

example : spreadNeedsCopy true .reference = true := by decide
example : spreadNeedsCopy true .primitive = false := by decide
example : spreadNeedsCopy false .reference = false := by decide
example : (ParserProofs.Runtime.JVMVarargSpreadPlan.run { spread := 1, componentIsReference := 1 }).copyArray = 1 := by decide
example : (ParserProofs.Runtime.JVMVarargSpreadPlan.run { spread := 1, componentIsReference := 0 }).copyArray = 0 := by decide
example : (ParserProofs.Runtime.JVMVarargSpreadPlan.run { spread := 0, componentIsReference := 1 }).copyArray = 0 := by decide

end ParserProofs.Tests.JVMVarargElement
