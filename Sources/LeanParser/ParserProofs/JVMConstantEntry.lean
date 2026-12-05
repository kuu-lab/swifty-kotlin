import ParserProofs.JVMConstantPool
import Std.Tactic.BVDecide

namespace ParserProofs.JVMConstantEntry

inductive Literal where
  | int (bits : UInt32)
  | float (bits : UInt32)
  | long (bits : UInt64)
  | double (bits : UInt64)
  | boolean (value : Bool)
  | string (utf8Index : UInt16)

structure Entry where
  tag : UInt8
  payloadSize : UInt8
  payload : UInt64

private def byte (bits : UInt64) (offset : UInt64) : UInt64 :=
  (bits >>> (8 * offset)) &&& 0xff

private def reverse16 (bits : UInt64) : UInt64 :=
  (byte bits 0 <<< 8) ||| byte bits 1

private def reverse32 (bits : UInt64) : UInt64 :=
  (reverse16 bits <<< 16) ||| reverse16 (bits >>> 16)

private def reverse64 (bits : UInt64) : UInt64 :=
  (reverse32 bits <<< 32) ||| reverse32 (bits >>> 32)

/-- The payload holds the classfile bytes in order from the least significant byte. -/
def encode : Literal → Entry
  | .int bits => ⟨3, 4, reverse32 bits.toUInt64⟩
  | .float bits => ⟨4, 4, reverse32 bits.toUInt64⟩
  | .long bits => ⟨5, 8, reverse64 bits⟩
  | .double bits => ⟨6, 8, reverse64 bits⟩
  | .boolean value => ⟨3, 4, if value then 0x01000000 else 0⟩
  | .string utf8Index => ⟨8, 2, reverse16 utf8Index.toUInt64⟩

private def readBE32 (payload : UInt64) : UInt64 :=
  (byte payload 0 <<< 24) ||| (byte payload 1 <<< 16) |||
    (byte payload 2 <<< 8) ||| byte payload 3

private def readBE64 (payload : UInt64) : UInt64 :=
  (byte payload 0 <<< 56) ||| (byte payload 1 <<< 48) |||
    (byte payload 2 <<< 40) ||| (byte payload 3 <<< 32) |||
    (byte payload 4 <<< 24) ||| (byte payload 5 <<< 16) |||
    (byte payload 6 <<< 8) ||| byte payload 7

theorem int_roundTrip (bits : UInt32) :
    readBE32 (encode (.int bits)).payload = bits.toUInt64 := by
  apply UInt64.eq_of_toBitVec_eq
  simp only [encode, readBE32, reverse32, reverse16, byte, UInt64.toBitVec_or,
    UInt64.toBitVec_and, UInt64.toBitVec_shiftLeft, UInt64.toBitVec_shiftRight, UInt32.toBitVec_toUInt64]
  bv_decide

theorem float_roundTrip (bits : UInt32) :
    readBE32 (encode (.float bits)).payload = bits.toUInt64 :=
  int_roundTrip bits

theorem long_roundTrip (bits : UInt64) :
    readBE64 (encode (.long bits)).payload = bits := by
  simp only [encode, readBE64, reverse64, reverse32, reverse16, byte]
  bv_decide

theorem double_roundTrip (bits : UInt64) :
    readBE64 (encode (.double bits)).payload = bits :=
  long_roundTrip bits

theorem boolean_as_int (value : Bool) :
    encode (.boolean value) = encode (.int (if value then 1 else 0)) := by
  cases value <;> rfl

theorem string_utf8_reference (utf8Index : UInt16) :
    (encode (.string utf8Index)).tag = 8 ∧
    (encode (.string utf8Index)).payloadSize = 2 ∧
    reverse16 (encode (.string utf8Index)).payload = utf8Index.toUInt64 := by
  refine ⟨rfl, rfl, ?_⟩
  apply UInt64.eq_of_toBitVec_eq
  simp only [encode, reverse16, byte, UInt64.toBitVec_or, UInt64.toBitVec_and,
    UInt64.toBitVec_shiftLeft, UInt64.toBitVec_shiftRight, UInt16.toBitVec_toUInt64]
  bv_decide

theorem encoded_width (literal : Literal) :
    JVMConstantPool.slotWidth (encode literal).tag =
      match literal with
      | .long _ | .double _ => 2
      | _ => 1 := by
  cases literal <;> rfl

theorem wide_reserves_following_slot (literal : Literal) (occupied index slots : Nat)
    (wide : (encode literal).payloadSize = 8)
    (placed : JVMConstantPool.place occupied none (encode literal).tag = .insert index slots) :
    index + 1 = occupied + slots := by
  apply JVMConstantPool.wide_reserves_following_slot _ placed
  cases literal <;> simp_all [encode]

end ParserProofs.JVMConstantEntry
