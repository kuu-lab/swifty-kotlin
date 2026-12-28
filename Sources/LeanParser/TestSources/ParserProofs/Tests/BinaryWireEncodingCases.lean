import ParserProofs.Runtime.BinaryWireEncodingRuntime
import ParserProofs.Runtime.InlineAnalysisRuntime

section

/- Original module: LEB128. -/

namespace ParserProofs.LEB128

open ParserProofs.Runtime

private theorem unsigned_byte_lt {bytes : List Nat} (canonical : CanonicalUnsigned bytes)
    {byte : Nat} (member : byte ∈ bytes) : byte < 256 := by
  induction bytes with
  | nil => simp at member
  | cons first rest ih =>
    rcases List.mem_cons.mp member with rfl | member
    · exact canonical.1
    · by_cases continues : 128 ≤ first
      · exact ih ((ite_eq_left continues ▸ canonical.2).2.2) member
      · simp [ite_eq_right continues ▸ canonical.2] at member

private theorem signed_byte_lt {bytes : List Nat} (canonical : CanonicalSigned bytes)
    {byte : Nat} (member : byte ∈ bytes) : byte < 256 := by
  induction bytes with
  | nil => simp at member
  | cons first rest ih =>
    rcases List.mem_cons.mp member with rfl | member
    · exact canonical.1
    · by_cases continues : 128 ≤ first
      · exact ih ((ite_eq_left continues ▸ canonical.2).2.1) member
      · simp [ite_eq_right continues ▸ canonical.2] at member

private theorem unpack_words (bytes : List Nat) (fits : bytes.length ≤ 10)
    (validBytes : ∀ byte ∈ bytes, byte < 256) :
    let words := (List.range 10).map fun i => UInt64.ofNat (bytes.getD i 0)
    ((words.take (UInt64.ofNat bytes.length).toNat).map fun word => word.toNat % 256) = bytes := by
  have count : (UInt64.ofNat bytes.length).toNat = bytes.length :=
    UInt64.toNat_ofNat_of_lt' (by change bytes.length < 2^64; omega)
  dsimp only
  rw [count]
  apply List.ext_getElem
  · simp [Nat.min_eq_left fits]
  · intro i _ hi
    simp only [List.getElem_map, List.getElem_take, List.getElem_range,
      List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hi, Option.getD_some]
    have byteFits := validBytes bytes[i] (List.mem_of_getElem rfl)
    rw [UInt64.toNat_ofNat_of_lt' (by change bytes[i] < 2^64; omega), Nat.mod_eq_of_lt byteFits]

private def resultBytes (result : LEB128Encoding.Result) : List Nat :=
  let words := [result.b0, result.b1, result.b2, result.b3, result.b4,
                result.b5, result.b6, result.b7, result.b8, result.b9]
  (words.take result.count.toNat).map fun word => word.toNat % 256

theorem unsigned_binding_bytes (value : UInt64) :
    resultBytes (LEB128Unsigned.run ⟨value⟩) = encodeUnsigned value.toNat :=
  unpack_words _ (encodeUnsigned_uint64_length_le_ten _ value.toNat_lt)
    (fun _ => unsigned_byte_lt (encodeUnsigned_canonical _))

theorem signed_binding_bytes (bits : UInt64) :
    resultBytes (LEB128Signed.run ⟨bits⟩) = encodeSigned bits.toInt64.toInt :=
  unpack_words _ (encodeSigned_int64_length_le_ten _ bits.toInt64.le_toInt bits.toInt64.toInt_lt)
    (fun _ => signed_byte_lt (encodeSigned_canonical _))

private theorem terminal_byte_sign (n : Int) :
    64 ≤ (encodeSigned n).getLast?.getD 0 ↔ n < 0 := by
  induction n using encodeSigned.induct with
  | case1 n copy chunk next terminal =>
    rw [encodeSigned.eq_1, ite_eq_left terminal]
    simp
    omega
  | case2 n copy chunk next nonterminal ih =>
    rw [encodeSigned.eq_1, ite_eq_right nonterminal]
    have tailNotEmpty := encodeSigned_ne_nil next
    cases h : encodeSigned next with
    | nil => exact (tailNotEmpty h).elim
    | cons first rest =>
      rw [List.getLast?_cons_cons]
      rw [h] at ih
      rw [ih]
      omega

theorem signed_binding_terminal_sign (bits : UInt64) :
    64 ≤ (resultBytes (LEB128Signed.run ⟨bits⟩)).getLast?.getD 0 ↔ bits.toInt64.toInt < 0 := by
  rw [signed_binding_bytes, terminal_byte_sign]

example : resultBytes (LEB128Unsigned.run ⟨0⟩) = [0] := by decide +kernel
example : resultBytes (LEB128Unsigned.run ⟨UInt64.ofNat (2^64 - 1)⟩) =
    [255, 255, 255, 255, 255, 255, 255, 255, 255, 1] := by decide +kernel
example : resultBytes (LEB128Signed.run ⟨Int64.minValue.toUInt64⟩) =
    [128, 128, 128, 128, 128, 128, 128, 128, 128, 127] := by decide +kernel
example : resultBytes (LEB128Signed.run ⟨Int64.maxValue.toUInt64⟩) =
    [255, 255, 255, 255, 255, 255, 255, 255, 255, 0] := by decide +kernel

example : encodeUnsigned 0 = [0] := by decide +kernel
example : encodeUnsigned 127 = [127] := by decide +kernel
example : encodeUnsigned 128 = [128, 1] := by decide +kernel
example : encodeUnsigned 16383 = [255, 127] := by decide +kernel
example : encodeUnsigned 16384 = [128, 128, 1] := by decide +kernel
example : encodeUnsigned (2^64 - 1) = [255, 255, 255, 255, 255, 255, 255, 255, 255, 1] := by decide +kernel

example : encodeSigned 0 = [0] := by decide +kernel
example : encodeSigned (-1) = [127] := by decide +kernel
example : encodeSigned 63 = [63] := by decide +kernel
example : encodeSigned 64 = [192, 0] := by decide +kernel
example : encodeSigned (-64) = [64] := by decide +kernel
example : encodeSigned (-65) = [191, 127] := by decide +kernel
example : encodeSigned 127 = [255, 0] := by decide +kernel
example : encodeSigned 128 = [128, 1] := by decide +kernel
example : encodeSigned (-128) = [128, 127] := by decide +kernel
example : encodeSigned (-129) = [255, 126] := by decide +kernel
example : encodeSigned (2^63 - 1) = [255, 255, 255, 255, 255, 255, 255, 255, 255, 0] := by decide +kernel
example : encodeSigned (-(2^63)) = [128, 128, 128, 128, 128, 128, 128, 128, 128, 127] := by decide +kernel

end ParserProofs.LEB128

end

section

/- Original module: ProtoFixed64. -/

namespace ParserProofs.Tests.ProtoFixed64

open ParserProofs.Runtime.ProtoFixed64

private def scan (bytes : Array UInt8) (offset : UInt64) : UInt8 × UInt64 × UInt64 :=
  let result := run ⟨ByteArray.mk bytes, offset⟩
  (result.outcome, result.consumed, result.value)

example : scan #[0x08, 0x07, 0x06, 0x05, 0x04, 0x03, 0x02, 0x01] 0 =
    (0, 8, 0x0102030405060708) := by decide

example : scan #[0xff, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x80, 0xff] 1 =
    (0, 8, 0x8007060504030201) := by decide

example : scan #[0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff] 0 =
    (0, 8, 0xffffffffffffffff) := by decide

example : scan #[0, 0, 0, 0, 0, 0, 0, 0] 0 = (0, 8, 0) := by decide
example : scan #[0, 0, 0, 0, 0, 0, 0, 0] 1 = (1, 0, 0) := by decide
example : scan #[0] 1 = (1, 0, 0) := by decide
example : scan #[0] 2 = (2, 0, 0) := by decide
example : scan #[] 0xffffffffffffffff = (2, 0, 0) := by decide

end ParserProofs.Tests.ProtoFixed64

end

section

namespace ParserProofs.Tests.InlineRecursiveCalleesWire

open ParserProofs.Runtime.InlineRecursiveCallees

private def scan (words : Array UInt64) : UInt64 × Array UInt64 :=
  let result := run ⟨words⟩
  (result.valid, result.positions)

#guard scan #[0] == (1, #[])
#guard scan #[1, 0] == (1, #[])
#guard scan #[1, 1, 0] == (1, #[0])
#guard scan #[1, 2, 0, 0] == (1, #[0])
#guard scan #[5, 1, 1, 1, 0, 1, 1, 1, 4, 0] == (1, #[0, 1, 2])
#guard scan #[3, 1, 1, 1, 2, 0] == (1, #[])
#guard scan #[] == (0, #[])
#guard scan #[0, 0] == (0, #[])
#guard scan #[2, 0] == (0, #[])
#guard scan #[1, 1] == (0, #[])
#guard scan #[1, 1, 1] == (0, #[])
#guard scan #[1, 0, 0] == (0, #[])
#guard scan #[0xffffffffffffffff] == (0, #[])
#guard scan #[1, 0xffffffffffffffff] == (0, #[])
#guard scan #[1, 1, 0xffffffffffffffff] == (0, #[])

end ParserProofs.Tests.InlineRecursiveCalleesWire

end
