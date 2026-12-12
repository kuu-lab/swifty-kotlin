/-
Record-shaped override visibility comparison for the generated scalar binding.
-/
import ParserProofs.GeneratedEnumCodes
import ParserProofs.OverrideVisibility

namespace ParserProofs.Runtime.OverrideVisibility

open ParserProofs.OverrideVisibility
open ParserProofs.GeneratedEnumCodes

structure Input where
  child : UInt8
  base : UInt8

structure Result where
  comparison : UInt8

private def decodeVisibility (tag : UInt8) : Option Visibility :=
  if tag.toNat == swiftVisibilityPrivate then some .privateMember
  else if tag.toNat == swiftVisibilityInternal then some .internalMember
  else if tag.toNat == swiftVisibilityProtected then some .protectedMember
  else if tag.toNat == swiftVisibilityPublic then some .publicMember
  else none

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
