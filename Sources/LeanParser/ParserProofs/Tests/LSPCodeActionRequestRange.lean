import ParserProofs.Runtime.LSPCodeActionRequestRange

namespace ParserProofs.Tests.LSPCodeActionRequestRange

open ParserProofs.Runtime.LSPCodeActionRequestRange

private def zero : UInt64 := 0x8000000000000000

example : (run ⟨zero, zero, zero + 2, zero, zero + 2, zero⟩).accepted = true := by decide
example : (run ⟨zero + 2, zero, zero + 2, zero, zero + 2, zero⟩).accepted = true := by decide
example : (run ⟨zero, zero - 1, zero + 2, zero, zero + 2, zero⟩).accepted = false := by decide
example : (run ⟨zero, zero, zero + 1, zero - 1, zero + 2, zero⟩).accepted = false := by decide
example : (run ⟨zero, zero + 1, zero, zero, zero + 2, zero⟩).accepted = false := by decide
example : (run ⟨zero, zero, zero + 2, zero + 1, zero + 2, zero⟩).accepted = false := by decide

end ParserProofs.Tests.LSPCodeActionRequestRange
