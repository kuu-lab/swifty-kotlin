set_option warningAsError true

namespace ParserProofs.KotlinMetadataD1Decode

def lowSevenBits (unit : Nat) : Nat := ((unit + 65535) % 65536) % 128

def packLoop (units : List Nat) (buffer bits : Nat) (acc : List UInt8) : List UInt8 :=
  match units with
  | [] => acc.reverse
  | unit :: rest =>
    let nextBuffer := buffer + lowSevenBits unit * 2 ^ bits
    let nextBits := bits + 7
    if nextBits >= 8 then
      packLoop rest (nextBuffer / 256) (nextBits - 8) (UInt8.ofNat (nextBuffer % 256) :: acc)
    else
      packLoop rest nextBuffer nextBits acc

def packLegacy (units : List Nat) : List UInt8 := packLoop units 0 0 []

def decodeUnits : List Nat → List UInt8
  | [] => []
  | marker :: rest =>
    if marker == 0 then
      rest.map fun unit => UInt8.ofNat (unit % 256)
    else if marker == 0xFFFF then
      packLegacy rest
    else
      packLegacy (marker :: rest)

theorem empty_input_decodes_empty : decodeUnits [] = [] := rfl

theorem zero_marker_uses_truncated_units :
    decodeUnits [0, 65, 0x20AC, 0xD83D] = [65, 172, 61] := by native_decide

theorem empty_legacy_payload_decodes_empty :
    decodeUnits [0xFFFF] = [] := by native_decide

theorem all_one_bit_payload_packs_in_order :
    decodeUnits [0xFFFF, 2, 2, 2, 2, 2, 2, 2, 2] = [129, 64, 32, 16, 8, 4, 2] := by native_decide

theorem increasing_bit_patterns_cross_unit_boundary :
    decodeUnits [0xFFFF, 2, 3, 4, 5] = [1, 193, 128] := by native_decide

theorem non_ascii_code_unit_contributes_low_seven_bits :
    decodeUnits [0xFFFF, 0x20AD, 2] = [172] := by native_decide

theorem missing_marker_starts_with_first_unit :
    decodeUnits [2, 2, 2, 2, 2, 2, 2, 2] = [129, 64, 32, 16, 8, 4, 2] := by native_decide

end ParserProofs.KotlinMetadataD1Decode
