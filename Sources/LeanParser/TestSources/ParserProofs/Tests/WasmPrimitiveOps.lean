import ParserProofs.Runtime.WasmPrimitiveOps
import ParserProofs.Runtime.WasmSectionsRuntime

namespace ParserProofs.Tests.WasmPrimitiveOps

open ParserProofs.Runtime.WasmPrimitiveOps

example : plan 3 = 0x7f := by decide
example : plan 10 = 0x159 := by decide
example : plan 14 = 0x200 := by decide
example : plan 15 = 0x37d := by decide
example : plan 16 = 0x400 := by decide
#guard (run ⟨#[8, 4, 13, 8]⟩).words == #[0x157, 0x81, 0x150, 0x157]

end ParserProofs.Tests.WasmPrimitiveOps

namespace ParserProofs.Tests.WasmSectionDataInput

open ParserProofs.Runtime.WasmCodeDataSectionsFFI

-- Two pairs: signed offset -1 and two bytes; offset 3 and empty payload.
-- This covers the first and final pair, offset bit reinterpretation, and order.
#guard (encode 11 #[0xffffffffffffffff, 2, 3, 0] ⟨#[0xaa, 0xbb]⟩).map ByteArray.data ==
  some #[2, 0, 0x41, 0x7f, 0x0b, 2, 0xaa, 0xbb, 0, 0x41, 3, 0x0b, 0]

#guard (encode 11 #[] ByteArray.empty).map ByteArray.data == some #[]
#guard (encode 11 #[0] ByteArray.empty).isNone
#guard (encode 11 #[0, 2] ⟨#[0xaa]⟩).isNone
#guard (encode 11 #[0, 0] ⟨#[0xaa]⟩).isNone

end ParserProofs.Tests.WasmSectionDataInput

namespace ParserProofs.Tests.WasmFunctionNames

open ParserProofs.WasmTypeImportFunction

#guard encodeFunctionNames [] == [4, 110, 97, 109, 101, 1, 1, 0]

#guard encodeFunctionNames [[], [0xC3, 0xA9]] ==
    [4, 110, 97, 109, 101, 1, 7, 2, 0, 0, 1, 2, 0xC3, 0xA9]

end ParserProofs.Tests.WasmFunctionNames
