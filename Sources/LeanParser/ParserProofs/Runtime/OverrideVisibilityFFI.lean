import ParserProofs.OverrideVisibility

namespace ParserProofs.Runtime.OverrideVisibilityFFI

open ParserProofs.OverrideVisibility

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

@[export kswiftk_lean_parser_compare_override_visibility]
def compareFromCodes (child base : UInt8) : UInt8 :=
  match decodeVisibility child, decodeVisibility base with
  | some child, some base => encodeComparison (compare child base)
  | _, _ => 255

end ParserProofs.Runtime.OverrideVisibilityFFI
