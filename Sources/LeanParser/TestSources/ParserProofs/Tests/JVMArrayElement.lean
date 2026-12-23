import ParserProofs.Runtime.JVMArrayElement
import ParserProofs.Runtime.JVMOpcodePlanningRuntime

namespace ParserProofs.Tests.JVMArrayElement

open ParserProofs.Runtime.JVMArrayElement

example : classify "[B".toUTF8 = .byte := by decide
example : classify "[Z".toUTF8 = .boolean := by decide
example : classify "[[I".toUTF8 = .nested := by decide
example : classify "[L漢字;".toUTF8 = .object := by decide
example : classify "[Ljava/lang/String".toUTF8 = .unsupported := by decide
example : classify "I".toUTF8 = .notArray := by decide
example : (ParserProofs.Runtime.JVMArrayOpcode.run ⟨.byteOrBoolean, true⟩).opcode = 0x54 := by decide

end ParserProofs.Tests.JVMArrayElement
