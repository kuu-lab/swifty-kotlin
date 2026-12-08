import ParserProofs.KlibBinaryEncoding
import Std.Tactic.BVDecide

namespace ParserProofs.KlibBinaryEncoding

/-- The low two bits of an encoded projection survive the packing exactly:
    bits at positions 2 and above never collide with the variance ordinal. -/
theorem typeProjection_low_roundtrip (t : UInt32) (enc : UInt64) :
    (((t.toUInt64 <<< 2) ||| (enc &&& 3)) &&& 3) = enc &&& 3 := by
  bv_decide

/-- Any value whose upper 32 bits are zero — in particular every zero-extended
    `UInt32` type index — roundtrips through the `(index << 2) | ordinal`
    packing and the `(code >>> 2)` recovery. -/
theorem typeProjection_index_roundtrip (x : UInt64) (enc : UInt64) :
    (x >>> 32) = 0 → (((x <<< 2) ||| (enc &&& 3)) >>> 2) = x := by
  bv_decide

/-- A nonzero encoded variance ordinal makes the packed code nonzero, so the
    `*` case and valid `.type` encodings never overlap. -/
theorem typeProjection_nonzero_when_low_nonzero (t : UInt32) (enc : UInt64) :
    ¬ (enc &&& 3 = 0) → ¬ (((t.toUInt64 <<< 2) ||| (enc &&& 3)) = 0) := by
  bv_decide

end ParserProofs.KlibBinaryEncoding
