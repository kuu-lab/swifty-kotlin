import ParserProofs.KlibIrFlags
import Std.Tactic.BVDecide

namespace ParserProofs.KlibIrFlags

/-- A three-bit field starting at bit 1 exactly recovers values encoded by
    shifting them into that field. -/
theorem visibility_field_roundtrip (x : UInt64) :
    x &&& 7 = x → (((x <<< 1) >>> 1) &&& 7) = x := by
  bv_decide

/-- A two-bit field starting at bit 4 exactly recovers modality encodings. -/
theorem modality_field_roundtrip (x : UInt64) :
    x &&& 3 = x → (((x <<< 4) >>> 4) &&& 3) = x := by
  bv_decide

/-- A three-bit field starting at bit 6 exactly recovers class-kind encodings. -/
theorem class_kind_field_roundtrip (x : UInt64) :
    x &&& 7 = x → (((x <<< 6) >>> 6) &&& 7) = x := by
  bv_decide

/-- A two-bit field starting at bit 6 exactly recovers member-kind encodings. -/
theorem member_kind_field_roundtrip (x : UInt64) :
    x &&& 3 = x → (((x <<< 6) >>> 6) &&& 3) = x := by
  bv_decide

/-- A two-bit field starting at bit 1 exactly recovers variance encodings. -/
theorem variance_field_roundtrip (x : UInt64) :
    x &&& 3 = x → (((x <<< 1) >>> 1) &&& 3) = x := by
  bv_decide

/-- Neighbouring bits do not leak across the boundaries of the declaration
    boolean range used by these decoders. -/
theorem boolean_bit_isolated :
    (((1 : UInt64) <<< 10) >>> 9) &&& 1 = 0 ∧
    (((1 : UInt64) <<< 10) >>> 10) &&& 1 = 1 ∧
    (((1 : UInt64) <<< 10) >>> 11) &&& 1 = 0 := by
  bv_decide

end ParserProofs.KlibIrFlags
