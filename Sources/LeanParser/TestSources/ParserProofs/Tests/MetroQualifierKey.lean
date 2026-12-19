import ParserProofs.AndroidDIPlugins

namespace ParserProofs.Tests.MetroQualifierKey

open ParserProofs.MetroQualifierKey

private def bytes (text : String) : List UInt8 := text.toUTF8.toList
private def text (output : List UInt8) : String := String.fromUTF8! output.toByteArray
private def be32 (value : Nat) : List UInt8 :=
  [UInt8.ofNat (value / 16777216 % 256), UInt8.ofNat (value / 65536 % 256), UInt8.ofNat (value / 256 % 256), UInt8.ofNat (value % 256)]
private def lenBytes (text : String) : List UInt8 := be32 (bytes text).length ++ bytes text
private def ann (descriptor : String) (elements : List UInt8) (count : Nat) : List UInt8 :=
  lenBytes descriptor ++ be32 count ++ elements
private def intElement (name : String) (bits : Nat) : List UInt8 :=
  lenBytes name ++ [1] ++ be32 bits

private def overrideInput : List UInt8 :=
  ann "LQ" (
    intElement "z" 1 ++
    intElement "a" 2 ++
    intElement "z" 3
  ) 3

example : canonicalQualifierKey overrideInput = some (bytes "LQa=I2,z=I3") := by decide +kernel

theorem array_order_is_preserved :
    text (encodeValue (.array [.int 1, .int 2])) = "[I1,I2]" ∧
    text (encodeValue (.array [.int 2, .int 1])) = "[I2,I1]" := by
  decide +kernel

theorem utf8_byte_length_is_used :
    text (encodeValue (.string (bytes "é"))) = "s2:é" ∧
    text (encodeValue (.string (bytes "😀"))) = "s4:😀" := by
  decide +kernel

theorem float_bits_are_preserved :
    text (encodeValue (.float 0x3f800000)) = "F1065353216" ∧
    text (encodeValue (.double 0x3ff0000000000000)) = "D4607182418800017408" := by
  decide +kernel

theorem signed_integer_bits_are_preserved :
    text (encodeValue (.int 0xffffffff)) = "I-1" ∧
    text (encodeValue (.long 0x8000000000000000)) = "J-9223372036854775808" := by
  decide +kernel

theorem integral_tag_matches_legacy_numeric_spelling :
    text (encodeValue (.integral 0xffffffff 66)) = "66:-1" := by
  decide +kernel

theorem nested_annotation_is_canonicalized :
    text (encodeValue (.annotation (bytes "LN") [.mk (bytes "z") (.int 1), .mk (bytes "a") (.int 2)])) =
      "LNa=I2,z=I1" := by
  decide +kernel


theorem nested_explicit_values_override_defaults :
    text (encodeValue (.annotation (bytes "LN")
      [.mk (bytes "first") (.string (bytes "d")),
       .mk (bytes "first") (.string (bytes "x"))])) = "LNfirst=s1:x" := by
  decide +kernel

end ParserProofs.Tests.MetroQualifierKey
