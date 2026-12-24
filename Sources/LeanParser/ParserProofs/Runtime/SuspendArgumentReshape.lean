/-
Record-shaped suspend argument reshape scan for the generated word binding.
-/
import ParserProofs.CoroutineCallLoweringPlans

namespace ParserProofs.Runtime.SuspendArgumentReshape

structure Input where
  argCount : UInt64
  masks : UInt64

structure Result where
  indices : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  ⟨((ParserProofs.reshapeSuspendArgIndices input.argCount.toNat input.masks.toNat).map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.SuspendArgumentReshape
