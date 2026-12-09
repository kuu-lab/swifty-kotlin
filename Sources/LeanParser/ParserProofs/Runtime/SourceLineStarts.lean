/-
Record-shaped source line-start index construction for the generated scan binding.
Input is the file bytes; output is the line-start offsets in the trailing array.
-/
import ParserProofs.SourcePositions

namespace ParserProofs.Runtime.SourceLineStarts

structure Input where
  bytes : ByteArray

structure Result where
  starts : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  ⟨(ParserProofs.SourcePositions.lineStarts input.bytes).map UInt64.ofNat⟩

end ParserProofs.Runtime.SourceLineStarts
