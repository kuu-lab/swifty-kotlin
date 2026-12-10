/-
Record-shaped serializer mask plan for the generated scan binding.
-/
import ParserProofs.SerializerMask

namespace ParserProofs.Runtime.SerializerMask

open ParserProofs

structure Input where
  flags : Array UInt64

structure Result where
  allMask : UInt64
  optionalMask : UInt64
  requiredMask : UInt64

-- @describe word
def run (input : Input) : Result :=
  let count := input.flags.size
  let hasDefault := fun i => input.flags[i]! != 0
  let (all, optional, required) := smPlan count hasDefault
  ⟨UInt64.ofNat all, UInt64.ofNat optional, UInt64.ofNat required⟩

end ParserProofs.Runtime.SerializerMask
