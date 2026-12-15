import ParserProofs.Runtime.JVMVarargElementSelection
import ParserProofs.Runtime.JVMVarargSpreadPlan

namespace ParserProofs.Tests.JVMVarargElement

open ParserProofs.JVMVarargElement

example : selectAction ⟨true, true, true, true, true⟩ .changed = .specialized := by native_decide
example : selectAction ⟨true, true, true, true, true⟩ .unchanged = .erased := by native_decide
example : selectAction ⟨true, true, true, true, true⟩ .unknown = .needsSubstitution := by native_decide
example : selectAction ⟨false, true, true, true, true⟩ .unknown = .erased := by native_decide
example : selectAction ⟨true, false, true, true, true⟩ .unknown = .erased := by native_decide
example : selectAction ⟨true, true, false, true, true⟩ .unknown = .erased := by native_decide
example : selectAction ⟨true, true, true, false, true⟩ .unknown = .erased := by native_decide
example : selectAction ⟨true, true, true, true, false⟩ .unknown = .erased := by native_decide

example : (ParserProofs.Runtime.JVMVarargElementSelection.run
    ⟨true, true, true, true, true, .changed⟩).action = .specialized := by native_decide
example : (ParserProofs.Runtime.JVMVarargElementSelection.run
    ⟨true, true, true, true, true, .unchanged⟩).action = .erased := by native_decide
example : (ParserProofs.Runtime.JVMVarargElementSelection.run
    ⟨true, true, true, true, true, .unknown⟩).action = .needsSubstitution := by native_decide
example : (ParserProofs.Runtime.JVMVarargElementSelection.run
    ⟨true, false, true, true, true, .unknown⟩).action = .erased := by native_decide

example : spreadNeedsCopy true .reference = true := by native_decide
example : spreadNeedsCopy true .primitive = false := by native_decide
example : spreadNeedsCopy false .reference = false := by native_decide
example : (ParserProofs.Runtime.JVMVarargSpreadPlan.run { spread := true, componentIsReference := true }).copyArray = true := by native_decide
example : (ParserProofs.Runtime.JVMVarargSpreadPlan.run { spread := true, componentIsReference := false }).copyArray = false := by native_decide
example : (ParserProofs.Runtime.JVMVarargSpreadPlan.run { spread := false, componentIsReference := true }).copyArray = false := by native_decide

end ParserProofs.Tests.JVMVarargElement
