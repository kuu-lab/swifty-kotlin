import ParserProofs.Runtime.WasmPrimitiveOps

namespace ParserProofs.Tests.WasmPrimitiveOps

open ParserProofs.Runtime.WasmPrimitiveOps

example : plan 3 = 0x7f := by decide
example : plan 10 = 0x159 := by decide
example : plan 14 = 0x200 := by decide
example : plan 15 = 0x37d := by decide
example : plan 16 = 0x400 := by decide
#guard (run ⟨#[8, 4, 13, 8]⟩).words == #[0x157, 0x81, 0x150, 0x157]

end ParserProofs.Tests.WasmPrimitiveOps
