import ParserProofs.Runtime.ReflectionMetadataRuntime

namespace ParserProofs.CompactIndexScalarCodec

theorem encode_byte_order (bits : UInt64) :
    let bytes := Runtime.CompactIndexScalarEncode.run ⟨bits⟩
    bytes.b0.toBitVec = bits.toBitVec.extractLsb' 0 8 ∧
    bytes.b1.toBitVec = bits.toBitVec.extractLsb' 8 8 ∧
    bytes.b2.toBitVec = bits.toBitVec.extractLsb' 16 8 ∧
    bytes.b3.toBitVec = bits.toBitVec.extractLsb' 24 8 ∧
    bytes.b4.toBitVec = bits.toBitVec.extractLsb' 32 8 ∧
    bytes.b5.toBitVec = bits.toBitVec.extractLsb' 40 8 ∧
    bytes.b6.toBitVec = bits.toBitVec.extractLsb' 48 8 ∧
    bytes.b7.toBitVec = bits.toBitVec.extractLsb' 56 8 := by
  refine ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩ <;>
    (ext i; simp [Runtime.CompactIndexScalarEncode.run, encode])

theorem decode_encode (bits : UInt64) : decode (encode bits) = bits := by
  apply UInt64.eq_of_toBitVec_eq
  simp only [decode, encode, UInt64.toBitVec_or, UInt64.toBitVec_shiftLeft,
    UInt8.toBitVec_toUInt64, UInt64.toBitVec_toUInt8, UInt64.toBitVec_shiftRight]
  ext i
  simp
  grind

private def loadAt (read : Nat → UInt8) (offset width : Nat) : Bytes :=
  let byte i := if i < width then read (offset + i) else 0
  ⟨byte 0, byte 1, byte 2, byte 3, byte 4, byte 5, byte 6, byte 7⟩

theorem unaligned_load (read : Nat → UInt8) (offset : Nat) :
    let b i := (read (offset + i)).toBitVec
    (Runtime.CompactIndexScalarDecode.run (loadAt read offset 1)).bits.toBitVec = (b 0).zeroExtend 64 ∧
    (Runtime.CompactIndexScalarDecode.run (loadAt read offset 2)).bits.toBitVec =
      (b 1 ++ b 0).zeroExtend 64 ∧
    (Runtime.CompactIndexScalarDecode.run (loadAt read offset 4)).bits.toBitVec =
      (b 3 ++ b 2 ++ b 1 ++ b 0).zeroExtend 64 ∧
    (Runtime.CompactIndexScalarDecode.run (loadAt read offset 8)).bits.toBitVec =
      b 7 ++ b 6 ++ b 5 ++ b 4 ++ b 3 ++ b 2 ++ b 1 ++ b 0 := by
  refine ⟨?_, ?_, ?_, ?_⟩ <;>
    (ext i; simp [Runtime.CompactIndexScalarDecode.run, loadAt, decode]; try grind)

theorem signed_roundtrip (width : Nat) (hwidth : width ≤ 64) (bits : BitVec width) :
    ((decode (encode (UInt64.ofBitVec (bits.zeroExtend 64)))).toBitVec.truncate width).toInt =
      bits.toInt := by
  rw [decode_encode]
  simp only [BitVec.truncate, BitVec.zeroExtend_eq_setWidth,
    BitVec.setWidth_setWidth_of_le bits hwidth, BitVec.setWidth_eq]

end ParserProofs.CompactIndexScalarCodec
