import ParserProofs.JVMConstantEntry

namespace ParserProofs.Runtime.JVMConstantEntry

open ParserProofs.JVMConstantEntry

structure Input where
  kind : UInt8
  bits : UInt64

-- @describe word
def run (input : Input) : Entry :=
  match input.kind with
  | 1 => encode (.int input.bits.toUInt32)
  | 2 => encode (.float input.bits.toUInt32)
  | 3 => encode (.long input.bits)
  | 4 => encode (.double input.bits)
  | 5 => encode (.boolean (input.bits != 0))
  | 6 => encode (.string input.bits.toUInt16)
  | _ => ⟨0, 0, 0⟩

end ParserProofs.Runtime.JVMConstantEntry
