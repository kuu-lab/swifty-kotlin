import Init.Omega
import Init.Data.SInt.Lemmas

namespace ParserProofs.MetadataConstDecimal

private def digits (n : Nat) (suffix : List UInt8) : List UInt8 :=
  let result := UInt8.ofNat (48 + n % 10) :: suffix
  if n < 10 then result else digits (n / 10) result
termination_by n
decreasing_by omega

private def parseDigits (limit : Nat) : List UInt8 → Nat → Option Nat
  | [], value => some value
  | byte :: rest, value =>
    let next := value * 10 + (byte.toNat - 48)
    if 48 ≤ byte.toNat ∧ byte.toNat ≤ 57 ∧ next ≤ limit then
      parseDigits limit rest next
    else none

private def parseMagnitude (limit : Nat) (input : List UInt8) : Option Nat :=
  match input with
  | [] => none
  | _ :: _ => parseDigits limit input 0

private theorem parseDigit (limit value digit : Nat) (rest : List UInt8)
    (hd : digit < 10) (hv : value * 10 + digit ≤ limit) :
    parseDigits limit (UInt8.ofNat (48 + digit) :: rest) value =
      parseDigits limit rest (value * 10 + digit) := by
  have hbyte : (UInt8.ofNat (48 + digit)).toNat = 48 + digit := by
    change (48 + digit) % 256 = 48 + digit
    rw [Nat.mod_eq_of_lt]
    change 48 + digit < 256
    omega
  simp only [parseDigits, hbyte, Nat.add_sub_cancel_left]
  split
  · rfl
  · omega

private theorem parseDigits_digits (limit n : Nat) (suffix : List UInt8) (h : n ≤ limit) :
    parseDigits limit (digits n suffix) 0 = parseDigits limit suffix n := by
  rw [digits]
  split
  · rename_i small
    have hmod : n % 10 = n := Nat.mod_eq_of_lt small
    simpa [hmod] using parseDigit limit 0 n suffix small (by simpa)
  · rw [parseDigits_digits limit (n / 10) _ (by omega)]
    have hvalue : n / 10 * 10 + n % 10 = n := by omega
    rw [parseDigit limit _ _ _ (by omega) (by omega), hvalue]
termination_by n
decreasing_by omega

private theorem digits_ne_nil (n : Nat) (suffix : List UInt8) : digits n suffix ≠ [] := by
  rw [digits]
  split
  · simp
  · apply digits_ne_nil
termination_by n
decreasing_by omega

private theorem parseMagnitude_digits (limit n : Nat) (h : n ≤ limit) :
    parseMagnitude limit (digits n []) = some n := by
  have nonempty := digits_ne_nil n []
  unfold parseMagnitude
  split
  · contradiction
  · simpa [parseDigits] using parseDigits_digits limit n [] h

def encodeUnsigned (value : Nat) : List UInt8 := digits value []

def decodeUnsigned (limit : Nat) : List UInt8 → Option Nat
  | 43 :: rest => parseMagnitude limit rest
  | 45 :: rest => parseMagnitude 0 rest
  | payload => parseMagnitude limit payload

def encodeSigned (value : Int64) : List UInt8 :=
  if value.toInt < 0 then 45 :: digits value.toInt.natAbs [] else digits value.toInt.natAbs []

def decodeSigned : List UInt8 → Option Int64
  | 43 :: rest => (parseMagnitude 9223372036854775807 rest).map (Int64.ofInt ∘ Int.ofNat)
  | 45 :: rest => (parseMagnitude 9223372036854775808 rest).map (Int64.ofInt ∘ Int.negOfNat)
  | payload => (parseMagnitude 9223372036854775807 payload).map (Int64.ofInt ∘ Int.ofNat)

private theorem digits_has_no_sign (n : Nat) (suffix : List UInt8) :
    ∃ byte rest, digits n suffix = byte :: rest ∧ byte ≠ 43 ∧ byte ≠ 45 := by
  rw [digits]
  split
  · refine ⟨_, _, rfl, ?_, ?_⟩ <;> intro h <;> have := congrArg UInt8.toNat h <;>
      simp [UInt8.toNat_ofNat, Nat.mod_eq_of_lt (show 48 + n % 10 < 256 by omega)] at this <;> omega
  · apply digits_has_no_sign
termination_by n
decreasing_by omega

theorem decode_encode_unsigned (limit n : Nat) (h : n ≤ limit) :
    decodeUnsigned limit (encodeUnsigned n) = some n := by
  obtain ⟨byte, rest, eq, notPlus, notMinus⟩ := digits_has_no_sign n []
  have parsed := parseMagnitude_digits limit n h
  unfold encodeUnsigned
  rw [eq] at parsed ⊢
  unfold decodeUnsigned
  split
  · simp_all
  · simp_all
  · exact parsed

theorem decode_encode_signed (value : Int64) :
    decodeSigned (encodeSigned value) = some value := by
  have lower := value.minValue_le_toInt
  have upper := value.toInt_lt
  change -9223372036854775808 ≤ value.toInt at lower
  change value.toInt < 9223372036854775808 at upper
  unfold encodeSigned
  split
  · rename_i negative
    rw [decodeSigned, parseMagnitude_digits _ _ (by omega)]
    change some (Int64.ofInt _) = some value
    have eq : Int.negOfNat value.toInt.natAbs = value.toInt := by
      rw [Int.negOfNat_eq]
      change -(value.toInt.natAbs : Int) = value.toInt
      rw [Int.ofNat_natAbs_of_nonpos (by omega), Int.neg_neg]
    simp [eq]
  · obtain ⟨byte, rest, eq, notPlus, notMinus⟩ := digits_has_no_sign value.toInt.natAbs []
    have parsed := parseMagnitude_digits 9223372036854775807 value.toInt.natAbs (by omega)
    rw [eq] at parsed ⊢
    unfold decodeSigned
    split
    · simp_all
    · simp_all
    · rw [parsed]
      change some (Int64.ofInt _) = some value
      have eq : (value.toInt.natAbs : Int) = value.toInt := by omega
      simp [eq]

end ParserProofs.MetadataConstDecimal
