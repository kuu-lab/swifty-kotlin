import ParserProofs.Runtime.InterpreterDispatchRuntime

namespace ParserProofs.Tests.InterpreterEquality

open ParserProofs.Runtime.InterpreterEquality

example : run ⟨0, 1, 1, 0x80000000, 0, 0⟩ = ⟨0⟩ := by native_decide
example : run ⟨1, 1, 1, 0x7ff0000000000001, 0xfff8000000000002, 0⟩ = ⟨1⟩ := by native_decide
example : run ⟨4, 1, 1, 0x8000000000000000, 0, 2⟩ = ⟨1⟩ := by native_decide
example : run ⟨5, 1, 1, 0x7fc00000, 0x7fc00000, 5⟩ = ⟨1⟩ := by native_decide

example (lhs rhs : UInt64) : run ⟨4, 0, 0, lhs, rhs, 4⟩ = ⟨1⟩ := by rfl
example (lhs rhs : UInt64) : run ⟨5, 0, 0, lhs, rhs, 0⟩ = ⟨1⟩ := by rfl
example (lhs rhs : UInt64) : run ⟨4, 1, 0, lhs, rhs, 2⟩ = ⟨2⟩ := by rfl
example (lhs rhs : UInt64) : run ⟨5, 2, 2, lhs, rhs, 1⟩ = ⟨4⟩ := by rfl

end ParserProofs.Tests.InterpreterEquality
