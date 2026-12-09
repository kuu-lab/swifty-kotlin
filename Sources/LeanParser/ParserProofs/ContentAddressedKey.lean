import Std

namespace ParserProofs.ContentAddressedKey

def lengthDigits (size : Nat) : ByteArray :=
  size.repr.toUTF8

def appendPart (material part : ByteArray) : ByteArray :=
  ((material ++ lengthDigits part.size).push 58) ++ part

def encode (parts : Array ByteArray) : ByteArray :=
  parts.foldl appendPart ByteArray.empty

def bytes (array : ByteArray) : List UInt8 :=
  array.data.toList

private theorem bytes_append (a b : ByteArray) : bytes (a ++ b) = bytes a ++ bytes b := by
  change bytes (b.copySlice 0 a a.size b.size false) = _
  simp [bytes, ByteArray.copySlice, ByteArray.size, Array.extract_empty_of_size_le_start]

private theorem bytes_push (a : ByteArray) (b : UInt8) : bytes (a.push b) = bytes a ++ [b] := by
  simp [bytes, ByteArray.push]

private theorem bytes_length (a : ByteArray) : (bytes a).length = a.size := by
  simp [bytes, ByteArray.size]

private theorem bytes_injective {a b : ByteArray} (h : bytes a = bytes b) : a = b := by
  cases a
  cases b
  simp [bytes] at h
  simp [h]

private theorem digitByte {digit : Nat} (h : digit < 10) :
    String.utf8EncodeChar (Nat.digitChar digit) = [UInt8.ofNat (48 + digit)] := by
  have casesDigit : digit = 0 ∨ digit = 1 ∨ digit = 2 ∨ digit = 3 ∨ digit = 4 ∨
      digit = 5 ∨ digit = 6 ∨ digit = 7 ∨ digit = 8 ∨ digit = 9 := by omega
  rcases casesDigit with h | h | h | h | h | h | h | h | h | h <;> subst digit <;> decide

private def decimalStep (acc : Nat) (byte : UInt8) : Nat :=
  acc * 10 + (byte.toNat - 48)

private theorem decimalStep_digit (acc digit : Nat) (h : digit < 10) :
    decimalStep acc (UInt8.ofNat (48 + digit)) = acc * 10 + digit := by
  simp [decimalStep, UInt8.toNat_ofNat, Nat.mod_eq_of_lt (show 48 + digit < 256 by omega)]
  omega

private theorem digitsCore_value (fuel size : Nat) (suffix : List Char) (h : size < fuel) :
    ((Nat.toDigitsCore 10 fuel size suffix).flatMap String.utf8EncodeChar).foldl decimalStep 0 =
      (suffix.flatMap String.utf8EncodeChar).foldl decimalStep size := by
  induction fuel generalizing size suffix with
  | zero => omega
  | succ fuel ih =>
    simp only [Nat.toDigitsCore]
    have digitLt : size % 10 < 10 := Nat.mod_lt _ (by decide)
    split
    next hdiv =>
      simp only [List.flatMap_cons, digitByte digitLt, List.singleton_append, List.foldl_cons,
        decimalStep_digit _ _ digitLt, Nat.zero_mul, Nat.zero_add]
      congr 1
      omega
    next hdiv =>
      rw [ih _ _ (by omega)]
      simp only [List.flatMap_cons, digitByte digitLt, List.singleton_append, List.foldl_cons,
        decimalStep_digit _ _ digitLt]
      congr 1
      omega

private theorem digitsCore_noColon (fuel size : Nat) (suffix : List Char)
    (clean : (58 : UInt8) ∉ suffix.flatMap String.utf8EncodeChar) :
    (58 : UInt8) ∉ (Nat.toDigitsCore 10 fuel size suffix).flatMap String.utf8EncodeChar := by
  induction fuel generalizing size suffix with
  | zero => exact clean
  | succ fuel ih =>
    simp only [Nat.toDigitsCore]
    have digitLt : size % 10 < 10 := Nat.mod_lt _ (by decide)
    have nextClean : (58 : UInt8) ∉ (Nat.digitChar (size % 10) :: suffix).flatMap String.utf8EncodeChar := by
      simp only [List.flatMap_cons, digitByte digitLt, List.singleton_append, List.mem_cons, not_or]
      refine ⟨?_, clean⟩
      intro eq
      have eqNat := congrArg UInt8.toNat eq
      simp [UInt8.toNat_ofNat, Nat.mod_eq_of_lt (show 48 + size % 10 < 256 by omega)] at eqNat
      omega
    split
    · exact nextClean
    · exact ih _ _ nextClean

private theorem lengthDigits_bytes (size : Nat) :
    bytes (lengthDigits size) = (Nat.toDigitsCore 10 (size + 1) size []).flatMap String.utf8EncodeChar := by
  change (((Nat.toDigitsCore 10 (size + 1) size []).flatMap String.utf8EncodeChar).toArray).toList = _
  simp

private theorem lengthDigits_value (size : Nat) :
    (bytes (lengthDigits size)).foldl decimalStep 0 = size := by
  rw [lengthDigits_bytes, digitsCore_value _ _ _ (by omega)]
  rfl

private theorem lengthDigits_noColon (size : Nat) :
    (58 : UInt8) ∉ bytes (lengthDigits size) := by
  rw [lengthDigits_bytes]
  exact digitsCore_noColon _ _ _ (by simp)

def encodeBytes : List ByteArray → List UInt8
  | [] => []
  | part :: rest => bytes (lengthDigits part.size) ++ 58 :: (bytes part ++ encodeBytes rest)

private theorem bytes_foldl (parts : List ByteArray) (material : ByteArray) :
    bytes (parts.foldl appendPart material) = bytes material ++ encodeBytes parts := by
  induction parts generalizing material with
  | nil => simp [encodeBytes]
  | cons part rest ih =>
    simp [List.foldl_cons, ih, encodeBytes, appendPart, bytes_append, bytes_push, List.append_assoc]

theorem encode_agrees (parts : Array ByteArray) : bytes (encode parts) = encodeBytes parts.toList := by
  unfold encode
  rw [← Array.foldl_toList, bytes_foldl]
  rfl

private def encodedPartBytes (part : ByteArray) : List UInt8 :=
  bytes (lengthDigits part.size) ++ 58 :: bytes part

private def reversedEncodeBytes : List ByteArray → List UInt8 → List UInt8
  | [], acc => acc
  | part :: rest, acc => reversedEncodeBytes rest ((encodedPartBytes part).reverse ++ acc)

private theorem reversedEncodeBytes_eq (parts : List ByteArray) (acc : List UInt8) :
    (reversedEncodeBytes parts acc).reverse = acc.reverse ++ encodeBytes parts := by
  induction parts generalizing acc with
  | nil => simp [reversedEncodeBytes, encodeBytes]
  | cons part rest ih =>
    simp [reversedEncodeBytes, ih, encodedPartBytes, encodeBytes, List.append_assoc]

private def encodeTR (parts : Array ByteArray) : ByteArray :=
  ByteArray.mk (reversedEncodeBytes parts.toList []).reverse.toArray

private theorem encodeTR_agrees (parts : Array ByteArray) :
    bytes (encodeTR parts) = encodeBytes parts.toList := by
  simp [encodeTR, bytes, reversedEncodeBytes_eq]

@[csimp] private theorem encode_eq_encodeTR : @encode = @encodeTR := by
  funext parts
  apply bytes_injective
  rw [encode_agrees, encodeTR_agrees]

theorem append_utf8_part (material : ByteArray) (part : String) :
    bytes (appendPart material part.toUTF8) =
      bytes material ++ bytes (lengthDigits part.utf8ByteSize) ++ [58] ++ bytes part.toUTF8 := by
  simp [appendPart, bytes_append, bytes_push]

private theorem take_header (header payload : List UInt8) (clean : (58 : UInt8) ∉ header) :
    (header ++ 58 :: payload).takeWhile (· != 58) = header := by
  induction header with
  | nil => simp
  | cons byte rest ih =>
    simp only [List.mem_cons, not_or] at clean
    simp [List.takeWhile_cons, Ne.symm clean.1, ih clean.2]

private theorem cons_eq {a b : ByteArray} {as bs : List ByteArray}
    (h : encodeBytes (a :: as) = encodeBytes (b :: bs)) : a = b ∧ encodeBytes as = encodeBytes bs := by
  simp only [encodeBytes] at h
  have headers := congrArg (List.takeWhile (· != (58 : UInt8))) h
  rw [take_header _ _ (lengthDigits_noColon _), take_header _ _ (lengthDigits_noColon _)] at headers
  have sizes := congrArg (List.foldl decimalStep 0) headers
  rw [lengthDigits_value, lengthDigits_value] at sizes
  rw [headers] at h
  have payloads : bytes a ++ encodeBytes as = bytes b ++ encodeBytes bs := by
    simpa using (List.append_right_inj _).mp h
  have lengths : (bytes a).length = (bytes b).length := by simpa [bytes_length] using sizes
  have partBytes := congrArg (List.take (bytes a).length) payloads
  rw [List.take_left, lengths, List.take_left] at partBytes
  refine ⟨bytes_injective partBytes, ?_⟩
  simpa [partBytes] using payloads

theorem encodeBytes_injective {as bs : List ByteArray}
    (h : encodeBytes as = encodeBytes bs) : as = bs := by
  induction as generalizing bs with
  | nil =>
    cases bs with
    | nil => rfl
    | cons b bs => simp [encodeBytes] at h
  | cons a as ih =>
    cases bs with
    | nil => simp [encodeBytes] at h
    | cons b bs =>
      obtain ⟨rfl, tails⟩ := cons_eq h
      rw [ih tails]

theorem encode_injective {as bs : Array ByteArray} (h : encode as = encode bs) : as = bs := by
  apply Array.toList_inj.mp
  apply encodeBytes_injective
  simpa only [encode_agrees] using congrArg bytes h

end ParserProofs.ContentAddressedKey
