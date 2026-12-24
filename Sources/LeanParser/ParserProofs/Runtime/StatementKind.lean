/-
Record-shaped statement kind classification for the generated scan binding.
-/
import ParserProofs.StatementAndDeclarationShapePlans

namespace ParserProofs.Runtime.StatementKind

open ParserProofs

structure Input where
  children : Array UInt64
  leadClass : UInt64

structure Result where
  encoded : UInt64

-- @describe word
def run (input : Input) : Result :=
  ⟨UInt64.ofNat (skEncode (skClassify input.leadClass.toNat (input.children.toList.map UInt64.toNat)))⟩

end ParserProofs.Runtime.StatementKind
