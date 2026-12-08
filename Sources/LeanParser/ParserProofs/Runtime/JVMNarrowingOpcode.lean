/-
Record-shaped JVM narrowing opcode selection for the generated scalar binding.
-/
import ParserProofs.JVMNumericConversion
import ParserProofs.Runtime.JVMNumericConversion

namespace ParserProofs.Runtime.JVMNarrowingOpcode

open ParserProofs.JVMNumericConversion
open ParserProofs.Runtime.JVMNumericConversion

structure Input where
  tag : UInt8

structure Result where
  opcode : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  ⟨((decodeKind input.tag).bind narrowing |>.map Opcode.byte).getD 0⟩

end ParserProofs.Runtime.JVMNarrowingOpcode
