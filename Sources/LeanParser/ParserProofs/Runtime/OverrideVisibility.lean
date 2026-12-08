/-
Record-shaped override visibility comparison for the generated scalar binding.
-/
import ParserProofs.OverrideVisibility

namespace ParserProofs.Runtime.OverrideVisibility

open ParserProofs.OverrideVisibility

structure Input where
  child : UInt8
  base : UInt8

structure Result where
  comparison : UInt8

private def decodeVisibility : UInt8 → Option Visibility
  | 0 => some .privateMember
  | 1 => some .internalMember
  | 2 => some .protectedMember
  | 3 => some .publicMember
  | _ => none

private def encodeComparison : Comparison → UInt8
  | .equal => 0
  | .narrower => 1
  | .wider => 2
  | .incomparable => 3

-- @describe scalar
def run (input : Input) : Result :=
  match decodeVisibility input.child, decodeVisibility input.base with
  | some child, some base => ⟨encodeComparison (compare child base)⟩
  | _, _ => ⟨255⟩

end ParserProofs.Runtime.OverrideVisibility
