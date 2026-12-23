import ParserProofs.Runtime.JVMOpcodePlanningRuntime

namespace ParserProofs.Tests.JVMBinaryEmission

open ParserProofs.Runtime.JVMBinaryEmission

example : (run ⟨.divide, .int, true, true, false⟩).emission = .divideUnsigned := by decide
example : (run ⟨.shr, .long, true, true, false⟩).opcode = 0x7d := by decide
example : (run ⟨.shr, .long, false, false, false⟩).opcode = 0x7b := by decide
example : (run ⟨.lessThan, .float, false, false, false⟩).comparisonPrelude = some 0x96 := by decide
example : (run ⟨.greaterThan, .double, false, false, false⟩).comparisonPrelude = some 0x97 := by decide
example : (run ⟨.notEqual, .other, false, false, true⟩).negateEquality = true := by decide

end ParserProofs.Tests.JVMBinaryEmission
