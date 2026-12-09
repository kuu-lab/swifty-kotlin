/-
Record-shaped klib function type shape parse for the generated scan binding.
-/
import ParserProofs.KlibFunctionTypeShape

namespace ParserProofs.Runtime.KlibFunctionTypeShape

open ParserProofs.KlibFunctionTypeShape

structure Input where
  units : Array UInt64

structure Result where
  status : UInt64
  arity : UInt64
  isSuspend : UInt64

-- @describe word
def run (input : Input) : Result :=
  match parseShape (input.units.toList.map UInt64.toNat) with
  | some shape => ⟨1, UInt64.ofNat shape.arity, if shape.isSuspend then 1 else 0⟩
  | none => ⟨0, 0, 0⟩

end ParserProofs.Runtime.KlibFunctionTypeShape
