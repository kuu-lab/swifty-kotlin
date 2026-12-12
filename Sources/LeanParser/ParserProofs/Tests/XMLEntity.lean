import ParserProofs.PlatformInterop

namespace ParserProofs.Tests.XMLEntity

open ParserProofs.XMLEntity

private def inputOf (scalars : List Nat) : ScalarInput :=
  ⟨scalars.length, fun index => scalars.getD index 0⟩

private def bytes (text : String) : List Nat :=
  text.toList.map Char.toNat

private def decode (text : String) : EntityPlan :=
  decodeEntityAt (inputOf (bytes text)) 0

example : decode "&amp;" = ⟨.success, 0x26, 5⟩ := by native_decide
example : decodeEntityAt (inputOf (bytes "xx&amp;")) 2 = ⟨.success, 0x26, 7⟩ := by native_decide
example : decode "&lt;" = ⟨.success, 0x3C, 4⟩ := by native_decide
example : decode "&gt;" = ⟨.success, 0x3E, 4⟩ := by native_decide
example : decode "&quot;" = ⟨.success, 0x22, 6⟩ := by native_decide
example : decode "&apos;" = ⟨.success, 0x27, 6⟩ := by native_decide

example : decode "&#65;" = ⟨.success, 65, 5⟩ := by native_decide
example : decode "&#+65;" = ⟨.success, 65, 6⟩ := by native_decide
example : decode "&#x41;" = ⟨.success, 65, 6⟩ := by native_decide
example : decode "&#x+1F600;" = ⟨.success, 0x1F600, 10⟩ := by native_decide
example : decode "&#128512;" = ⟨.success, 0x1F600, 9⟩ := by native_decide
example : decode "&#x10FFFF;" = ⟨.success, 0x10FFFF, 10⟩ := by native_decide
example : decode "&#0;" = ⟨.success, 0, 4⟩ := by native_decide

example : decode "&#xD800;" = ⟨.unknownEntity, 0, 8⟩ := by native_decide
example : decode "&#55296;" = ⟨.unknownEntity, 0, 8⟩ := by native_decide
example : decode "&#x110000;" = ⟨.unknownEntity, 0, 10⟩ := by native_decide
example : decode "&#4294967296;" = ⟨.unknownEntity, 0, 13⟩ := by native_decide
example : decode "&nope;" = ⟨.unknownEntity, 0, 6⟩ := by native_decide
example : decode "&#X41;" = ⟨.unknownEntity, 0, 6⟩ := by native_decide

example : decode "&amp" = ⟨.missingSemicolon, 0, 4⟩ := by native_decide
example : decode "&abcdefghijkl;" = ⟨.unknownEntity, 0, 14⟩ := by native_decide
example : decode "&abcdefghijklm;" = ⟨.missingSemicolon, 0, 13⟩ := by native_decide
example : decode "x" = ⟨.notEntity, 0, 0⟩ := by native_decide

theorem decode_amp_instance :
    decode "&amp;" = ⟨.success, 0x26, 5⟩ := by
  native_decide

theorem decode_supplementary_plane_instance :
    decode "&#x1F600;" = ⟨.success, 0x1F600, 9⟩ := by
  native_decide

theorem decode_surrogate_rejected_instance :
    decode "&#xD800;" = ⟨.unknownEntity, 0, 8⟩ := by
  native_decide

end ParserProofs.Tests.XMLEntity
