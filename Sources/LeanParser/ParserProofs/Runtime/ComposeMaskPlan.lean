/-
Record-shaped compose mask plan for the generated word binding.
-/
import ParserProofs.ComposeMaskPlan

namespace ParserProofs.Runtime.ComposeMaskPlan

structure Input where
  paramCount : UInt64
  hasDefault : UInt8
  maskCount : UInt64

structure Result where
  valid : UInt8
  changes : UInt64
  defaults : UInt64

-- @describe word
def run (input : Input) : Result :=
  match ParserProofs.composeMaskPlan input.paramCount.toNat (input.hasDefault != 0) input.maskCount.toNat with
  | some (changes, defaults) => ⟨1, UInt64.ofNat changes, UInt64.ofNat defaults⟩
  | none => ⟨0, 0, 0⟩

end ParserProofs.Runtime.ComposeMaskPlan
