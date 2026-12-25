import Std.Data.HashMap.Lemmas

/-!
# CRC-32 (KUU-4950)

Bit-level reference specification of the reflected-polynomial `0xEDB88320`
CRC-32 used by the ZIP reader and the JAR writer. The continuation API
carries the finalized checksum, with zero as the checksum of an empty prefix.
-/

namespace ParserProofs

/-- One bit step of the reflected update. -/
def crc32BitStep (crc : UInt32) : UInt32 :=
  if crc &&& 1 == 0 then crc >>> 1 else (crc >>> 1) ^^^ 0xEDB88320

/-- One byte step: xor the byte into the low bits, then 8 bit steps. -/
def crc32ByteStep (crc : UInt32) (byte : UInt8) : UInt32 :=
  let start := crc ^^^ (UInt32.ofNat byte.toNat)
  let step1 := crc32BitStep start
  let step2 := crc32BitStep step1
  let step3 := crc32BitStep step2
  let step4 := crc32BitStep step3
  let step5 := crc32BitStep step4
  let step6 := crc32BitStep step5
  let step7 := crc32BitStep step6
  crc32BitStep step7

/-- Running update over a byte list, continuing from a prior state. -/
def crc32Update (state : UInt32) : List UInt8 → UInt32
  | [] => state
  | b :: rest => crc32Update (crc32ByteStep state b) rest

def crc32Resume (checksum : UInt32) (bytes : List UInt8) : UInt32 :=
  ~~~(crc32Update (~~~checksum) bytes)

/-- Full checksum: seed `0xFFFFFFFF`, complement at the end. -/
def crc32 (bytes : List UInt8) : UInt32 :=
  crc32Resume 0 bytes

@[specialize]
def crc32UpdateFrom (read : Nat → UInt8) (offset : Nat) (state : UInt32) : Nat → UInt32
  | 0 => state
  | count + 1 => crc32UpdateFrom read (offset + 1) (crc32ByteStep state (read offset)) count

@[inline]
def crc32ResumeFrom (read : Nat → UInt8) (count : Nat) (checksum : UInt32) : UInt32 :=
  ~~~(crc32UpdateFrom read 0 (~~~checksum) count)

theorem crc32UpdateFrom_eq (read : Nat → UInt8) (offset : Nat) (state : UInt32) (count : Nat) :
    crc32UpdateFrom read offset state count =
      crc32Update state ((List.range' offset count).map read) := by
  induction count generalizing offset state with
  | zero => rfl
  | succ count ih =>
    rw [crc32UpdateFrom, List.range'_succ, List.map_cons, crc32Update, ih]

theorem crc32ResumeFrom_eq (read : Nat → UInt8) (count : Nat) (checksum : UInt32) :
    crc32ResumeFrom read count checksum = crc32Resume checksum ((List.range' 0 count).map read) := by
  simp [crc32ResumeFrom, crc32Resume, crc32UpdateFrom_eq]

theorem crc32Update_append (state : UInt32) (first second : List UInt8) :
    crc32Update state (first ++ second) = crc32Update (crc32Update state first) second := by
  induction first generalizing state with
  | nil => rfl
  | cons byte rest ih => simp [crc32Update, ih]

theorem crc32Resume_append (checksum : UInt32) (first second : List UInt8) :
    crc32Resume checksum (first ++ second) = crc32Resume (crc32Resume checksum first) second := by
  simp [crc32Resume, crc32Update_append]

theorem crc32Resume_chunks (checksum : UInt32) (chunks : List (List UInt8)) :
    chunks.foldl crc32Resume checksum = crc32Resume checksum chunks.flatten := by
  induction chunks generalizing checksum with
  | nil => simp [crc32Resume, crc32Update]
  | cons chunk rest ih => simp [ih, crc32Resume_append]

theorem crc32_spec (bytes : List UInt8) : crc32 bytes = ~~~(crc32Update 0xFFFFFFFF bytes) := rfl

end ParserProofs

namespace ParserProofs.ContentAddressedEntryHeader

def magic : List UInt8 := "KSWKCAS1\n".toUTF8.data.toList

def digestLength : Nat := 64

def newline : UInt8 := 10

def headerSize : Nat := magic.length + digestLength + 1

def isLowerHex (byte : UInt8) : Bool :=
  (0x30 ≤ byte && byte ≤ 0x39) || (0x61 ≤ byte && byte ≤ 0x66)

def validDigest (bytes : List UInt8) : Bool :=
  bytes.length == digestLength && bytes.all isLowerHex

def encodeHeader (digest : List UInt8) : List UInt8 :=
  magic ++ digest ++ [newline]

def scanHeader (entry : List UInt8) : Option (List UInt8) :=
  let rest := entry.drop magic.length
  let digest := rest.take digestLength
  if entry.take magic.length == magic && validDigest digest &&
      (rest.drop digestLength).head? == some newline then
    some digest
  else
    none

def matchesDigest (entry computedDigest : List UInt8) : Bool :=
  scanHeader entry == some computedDigest

theorem validDigest_iff {digest : List UInt8} :
    validDigest digest = true ↔ digest.length = 64 ∧ ∀ byte ∈ digest,
      (0x30 ≤ byte ∧ byte ≤ 0x39) ∨ (0x61 ≤ byte ∧ byte ≤ 0x66) := by
  simp [validDigest, digestLength, isLowerHex]

theorem headerSize_eq : headerSize = 74 := by decide

theorem scanHeader_take_headerSize (entry : List UInt8) :
    scanHeader (entry.take headerSize) = scanHeader entry := by
  have magicFits : min magic.length headerSize = magic.length := by
    apply Nat.min_eq_left
    unfold headerSize
    omega
  have restSize : headerSize - magic.length = digestLength + 1 := by
    unfold headerSize
    omega
  simp only [scanHeader, List.take_take, magicFits, List.drop_take, restSize,
    Nat.min_eq_left (Nat.le_succ digestLength)]
  simp [List.head?_take, Nat.add_sub_cancel_left]

theorem encodeHeader_length {digest : List UInt8} (valid : validDigest digest = true) :
    (encodeHeader digest).length = headerSize := by
  have size := (validDigest_iff.mp valid).1
  simp [encodeHeader, headerSize, digestLength, size]

theorem drop_encodedHeader {digest payload : List UInt8}
    (valid : validDigest digest = true) :
    (encodeHeader digest ++ payload).drop headerSize = payload :=
  List.drop_left' (encodeHeader_length valid)

private theorem scanHeader_encoded {digest payload : List UInt8}
    (valid : validDigest digest = true) :
    scanHeader (encodeHeader digest ++ payload) = some digest := by
  have size : digest.length = digestLength := (validDigest_iff.mp valid).1
  have encoded : encodeHeader digest ++ payload = magic ++ (digest ++ (newline :: payload)) := by
    simp [encodeHeader, List.append_assoc]
  rw [encoded]
  simp only [scanHeader, List.take_left, List.drop_left]
  rw [List.take_left' size, List.drop_left' size]
  simp [valid]

theorem scanHeader_iff {entry digest : List UInt8} :
    scanHeader entry = some digest ↔
      validDigest digest = true ∧ ∃ payload, entry = encodeHeader digest ++ payload := by
  constructor
  · intro scanned
    unfold scanHeader at scanned
    dsimp only at scanned
    split at scanned
    next accepted =>
      simp only [Bool.and_eq_true, beq_iff_eq] at accepted
      obtain ⟨⟨magicEq, valid⟩, separator⟩ := accepted
      simp only [Option.some.injEq] at scanned
      subst digest
      refine ⟨valid, (entry.drop magic.length).drop (digestLength + 1), ?_⟩
      have rest := List.take_append_drop digestLength (entry.drop magic.length)
      have entryParts := List.take_append_drop magic.length entry
      have suffix : (entry.drop magic.length).drop digestLength =
          newline :: (entry.drop magic.length).drop (digestLength + 1) := by
        cases h : List.drop digestLength (List.drop magic.length entry) with
        | nil => simp [h] at separator
        | cons byte tail =>
          have first : byte = newline := by simpa [h] using separator
          have tailEq : (entry.drop magic.length).drop (digestLength + 1) = tail := by
            rw [← List.drop_drop, h]
            rfl
          simp [first, tailEq]
      rw [magicEq, ← rest, suffix] at entryParts
      simpa [encodeHeader, List.append_assoc] using entryParts.symm
    next => contradiction
  · rintro ⟨valid, payload, rfl⟩
    exact scanHeader_encoded valid

theorem matchesDigest_iff {entry computedDigest : List UInt8} :
    matchesDigest entry computedDigest = true ↔
      validDigest computedDigest = true ∧
        ∃ payload, entry = encodeHeader computedDigest ++ payload := by
  simpa [matchesDigest] using (scanHeader_iff (entry := entry) (digest := computedDigest))

theorem acceptsExactlyMatchingPayload (sha256Hex : List UInt8 → List UInt8)
    {digest payload : List UInt8} (valid : validDigest digest = true) :
    matchesDigest (encodeHeader digest ++ payload) (sha256Hex payload) = true ↔
      digest = sha256Hex payload := by
  simp [matchesDigest, scanHeader_encoded valid]

theorem matchesPayload_iff (sha256Hex : List UInt8 → List UInt8) {entry : List UInt8} :
    matchesDigest entry (sha256Hex (entry.drop headerSize)) = true ↔
      ∃ payload, validDigest (sha256Hex payload) = true ∧
        entry = encodeHeader (sha256Hex payload) ++ payload := by
  constructor
  · intro accepted
    obtain ⟨valid, payload, layout⟩ := matchesDigest_iff.mp accepted
    have boundary : entry.drop headerSize = payload := by
      rw [layout] at ⊢
      exact drop_encodedHeader valid
    rw [boundary] at valid layout
    exact ⟨payload, valid, layout⟩
  · rintro ⟨payload, valid, rfl⟩
    rw [drop_encodedHeader valid]
    exact (acceptsExactlyMatchingPayload sha256Hex valid).mpr rfl

end ParserProofs.ContentAddressedEntryHeader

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
  simp [bytes, ByteArray.data_append]

private theorem bytes_push (a : ByteArray) (b : UInt8) : bytes (a.push b) = bytes a ++ [b] := by
  simp [bytes, ByteArray.push]

private theorem bytes_length (a : ByteArray) : (bytes a).length = a.size := by
  simp only [bytes, Array.length_toList, ByteArray.size]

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
  simp [lengthDigits, bytes, Nat.repr, Nat.toDigits, String.toUTF8, String.toByteArray_ofList, List.utf8Encode]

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
  rw [List.takeWhile_append_of_pos (by grind)]
  simp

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

set_option warningAsError true

namespace ParserProofs.FNV1a64

def offsetBasis : UInt64 := 0xcbf29ce484222325
def prime : UInt64 := 0x100000001b3

def step (state : UInt64) (byte : UInt8) : UInt64 :=
  (state ^^^ byte.toUInt64) * prime

def fnv1a64 (state : UInt64) (bytes : Array UInt8) : UInt64 :=
  bytes.foldl step state

theorem fnv1a64_empty (state : UInt64) : fnv1a64 state #[] = state := rfl

theorem fnv1a64_cons (state : UInt64) (byte : UInt8) (rest : Array UInt8) :
    fnv1a64 state (#[byte] ++ rest) = fnv1a64 (step state byte) rest := by
  simp [fnv1a64]

theorem fnv1a64_append (state : UInt64) (left right : Array UInt8) :
    fnv1a64 state (left ++ right) = fnv1a64 (fnv1a64 state left) right := by
  simp [fnv1a64]

theorem fnv1a64_push (state : UInt64) (bytes : Array UInt8) (byte : UInt8) :
    fnv1a64 state (bytes.push byte) = step (fnv1a64 state bytes) byte := by
  unfold fnv1a64
  rw [← Array.foldl_toList]
  simp [List.foldl_append]

def packedByte (word : UInt64) (index : Nat) : UInt8 :=
  ((word >>> (8 * index).toUInt64) &&& 0xff).toUInt8

def hashPackedWordSpec (state word : UInt64) : Nat → UInt64
  | 0 => state
  | count + 1 => step (hashPackedWordSpec state word count) (packedByte word count)

def unpackWord (word : UInt64) : Nat → Array UInt8
  | 0 => #[]
  | count + 1 => (unpackWord word count).push (packedByte word count)

theorem hashPackedWordSpec_eq_unpack (state word : UInt64) (count : Nat) :
    hashPackedWordSpec state word count = fnv1a64 state (unpackWord word count) := by
  induction count with
  | zero => rfl
  | succ n ih =>
      simp [hashPackedWordSpec, unpackWord, fnv1a64_push, ih]

def hashPackedWord (state word : UInt64) (count : Nat) : UInt64 :=
  if count = 8 then
    step (step (step (step (step (step (step (step state (packedByte word 0)) (packedByte word 1)) (packedByte word 2)) (packedByte word 3)) (packedByte word 4)) (packedByte word 5)) (packedByte word 6)) (packedByte word 7)
  else
    hashPackedWordSpec state word count

theorem hashPackedWord_eq_unpack (state word : UInt64) (count : Nat) (h : count ≤ 8) :
    hashPackedWord state word count = fnv1a64 state (unpackWord word count) := by
  unfold hashPackedWord
  by_cases h8 : count = 8
  · subst count
    rfl
  · simp [h8, hashPackedWordSpec_eq_unpack]

def hashPacked (state : UInt64) (byteCount : Nat) (words : Array UInt64) : UInt64 :=
  (words.foldl (fun acc word =>
    let count := min (byteCount - acc.2) 8
    (hashPackedWord acc.1 word count, acc.2 + count)) (state, 0)).1

end ParserProofs.FNV1a64

namespace ParserProofs.FileFingerprintSHA256

structure State where
  a : UInt32
  b : UInt32
  c : UInt32
  d : UInt32
  e : UInt32
  f : UInt32
  g : UInt32
  h : UInt32
  deriving Inhabited

private def initial : State :=
  ⟨0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
   0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19⟩

@[inline] private def rotr (x n : UInt32) : UInt32 :=
  (x >>> n) ||| (x <<< (32 - n))

@[inline] private def smallSigma0 (x : UInt32) : UInt32 :=
  rotr x 7 ^^^ rotr x 18 ^^^ (x >>> 3)

@[inline] private def smallSigma1 (x : UInt32) : UInt32 :=
  rotr x 17 ^^^ rotr x 19 ^^^ (x >>> 10)

@[inline] private def bigSigma0 (x : UInt32) : UInt32 :=
  rotr x 2 ^^^ rotr x 13 ^^^ rotr x 22

@[inline] private def bigSigma1 (x : UInt32) : UInt32 :=
  rotr x 6 ^^^ rotr x 11 ^^^ rotr x 25

@[inline] private def choose (x y z : UInt32) : UInt32 :=
  (x &&& y) ^^^ (~~~x &&& z)

@[inline] private def majority (x y z : UInt32) : UInt32 :=
  (x &&& y) ^^^ (x &&& z) ^^^ (y &&& z)

@[inline] private def scheduleWord (w16 w15 w7 w2 : UInt32) : UInt32 :=
  w16 + smallSigma0 w15 + w7 + smallSigma1 w2

private def schedulePrefix (readWord : Fin 16 → UInt32) (steps : Nat) :
    Vector UInt32 (16 + steps) :=
  Nat.rec (motive := fun i => Vector UInt32 (16 + i)) (Vector.ofFn readWord)
    (fun i words => words.push (scheduleWord words[i] words[i + 1] words[i + 9] words[i + 14])) steps

private def schedule (readWord : Fin 16 → UInt32) : Vector UInt32 64 :=
  schedulePrefix readWord 48

private def constants : Vector UInt32 64 := #v[
  0x428A2F98, 0x71374491, 0xB5C0FBCF, 0xE9B5DBA5, 0x3956C25B, 0x59F111F1, 0x923F82A4, 0xAB1C5ED5,
  0xD807AA98, 0x12835B01, 0x243185BE, 0x550C7DC3, 0x72BE5D74, 0x80DEB1FE, 0x9BDC06A7, 0xC19BF174,
  0xE49B69C1, 0xEFBE4786, 0x0FC19DC6, 0x240CA1CC, 0x2DE92C6F, 0x4A7484AA, 0x5CB0A9DC, 0x76F988DA,
  0x983E5152, 0xA831C66D, 0xB00327C8, 0xBF597FC7, 0xC6E00BF3, 0xD5A79147, 0x06CA6351, 0x14292967,
  0x27B70A85, 0x2E1B2138, 0x4D2C6DFC, 0x53380D13, 0x650A7354, 0x766A0ABB, 0x81C2C92E, 0x92722C85,
  0xA2BFE8A1, 0xA81A664B, 0xC24B8B70, 0xC76C51A3, 0xD192E819, 0xD6990624, 0xF40E3585, 0x106AA070,
  0x19A4C116, 0x1E376C08, 0x2748774C, 0x34B0BCB5, 0x391C0CB3, 0x4ED8AA4A, 0x5B9CCA4F, 0x682E6FF3,
  0x748F82EE, 0x78A5636F, 0x84C87814, 0x8CC70208, 0x90BEFFFA, 0xA4506CEB, 0xBEF9A3F7, 0xC67178F2]

@[inline] private def step (s : State) (k w : UInt32) : State :=
  let t1 := s.h + bigSigma1 s.e + choose s.e s.f s.g + k + w
  let t2 := bigSigma0 s.a + majority s.a s.b s.c
  ⟨t1 + t2, s.a, s.b, s.c, s.d + t1, s.e, s.f, s.g⟩

-- Pass the working words as scalars so the hot loop can keep them in registers.
private def roundScan (words : @& Vector UInt32 64) (i fuel : Nat) (bound : i + fuel ≤ 64)
    (a b c d e f g h : UInt32) : State :=
  match fuel with
  | 0 => ⟨a, b, c, d, e, f, g, h⟩
  | fuel + 1 =>
    have hi : i < 64 := by omega
    let next := step ⟨a, b, c, d, e, f, g, h⟩ constants[i] words[i]
    roundScan words (i + 1) fuel (by omega) next.a next.b next.c next.d next.e next.f next.g next.h

private def rounds (s : State) (words : Vector UInt32 64) : State :=
  roundScan words 0 64 (by decide) s.a s.b s.c s.d s.e s.f s.g s.h

private def feedForward (s t : State) : State :=
  ⟨s.a + t.a, s.b + t.b, s.c + t.c, s.d + t.d, s.e + t.e, s.f + t.f, s.g + t.g, s.h + t.h⟩

@[inline] private def decodeWord (a b c d : UInt8) : UInt32 :=
  (a.toUInt32 <<< 24) ||| (b.toUInt32 <<< 16) ||| (c.toUInt32 <<< 8) ||| d.toUInt32

@[inline] private def readWordAt (readByte : Nat → UInt8) (offset : Nat) : UInt32 :=
  decodeWord (readByte offset) (readByte (offset + 1)) (readByte (offset + 2)) (readByte (offset + 3))

@[specialize] private def compress (s : State) (readWord : Fin 16 → UInt32) : State :=
  feedForward s (rounds s (schedule readWord))

private def paddedTailSize (remaining : Nat) : Nat := if remaining < 56 then 64 else 128

private def encodeLength (length : Nat) : UInt64 := UInt64.ofNat (length * 8)

@[inline] private def lengthByte (bits : UInt64) (index : Nat) : UInt8 :=
  (bits >>> UInt64.ofNat (8 * (7 - index))).toUInt8

@[inline] private def tailByte (readByte : Nat → UInt8) (length remaining offset : Nat) : UInt8 :=
  if offset < remaining then readByte (length - remaining + offset)
  else if offset == remaining then 0x80
  else
    let lengthStart := paddedTailSize remaining - 8
    if offset < lengthStart then 0 else lengthByte (encodeLength length) (offset - lengthStart)

@[inline] private def encodeWord (word : UInt32) : List UInt8 :=
  [(word >>> 24).toUInt8, (word >>> 16).toUInt8, (word >>> 8).toUInt8, word.toUInt8]

private def stateWords (s : State) : List UInt32 := [s.a, s.b, s.c, s.d, s.e, s.f, s.g, s.h]

private def digestBytes (s : State) : List UInt8 := (stateWords s).flatMap encodeWord

@[specialize] def digest (readWord : Nat → UInt32) (readByte : Nat → UInt8) (length : Nat) : ByteArray := Id.run do
  let remaining := length % 64
  let mut state := initial
  for block in [:length / 64] do
    state := compress state (fun i => readWord (block * 64 + i.val * 4))
  let readTail := tailByte readByte length remaining
  for block in [:paddedTailSize remaining / 64] do
    state := compress state (fun i => readWordAt readTail (block * 64 + i.val * 4))
  return (digestBytes state).foldl ByteArray.push (ByteArray.emptyWithCapacity 32)

theorem sigma_words (x : UInt32) :
    (smallSigma0 x).toBitVec = (x.toBitVec.rotateRight 7 ^^^ x.toBitVec.rotateRight 18 ^^^
      (x.toBitVec >>> (3 : Nat))) ∧
    (smallSigma1 x).toBitVec = (x.toBitVec.rotateRight 17 ^^^ x.toBitVec.rotateRight 19 ^^^
      (x.toBitVec >>> (10 : Nat))) ∧
    (bigSigma0 x).toBitVec = (x.toBitVec.rotateRight 2 ^^^ x.toBitVec.rotateRight 13 ^^^
      x.toBitVec.rotateRight 22) ∧
    (bigSigma1 x).toBitVec = (x.toBitVec.rotateRight 6 ^^^ x.toBitVec.rotateRight 11 ^^^
      x.toBitVec.rotateRight 25) := by
  refine ⟨?_, ?_, ?_, ?_⟩ <;>
    (ext i; simp [smallSigma0, smallSigma1, bigSigma0, bigSigma1, rotr]; grind)

theorem boolean_words (x y z : UInt32) :
    (choose x y z).toBitVec = ((x.toBitVec &&& y.toBitVec) ||| (~~~x.toBitVec &&& z.toBitVec)) ∧
    (majority x y z).toBitVec =
      ((x.toBitVec &&& y.toBitVec) ||| (x.toBitVec &&& z.toBitVec) ||| (y.toBitVec &&& z.toBitVec)) := by
  constructor <;> (ext i; simp [choose, majority]; grind)

theorem schedule_word_mod32 (w16 w15 w7 w2 : UInt32) :
    (scheduleWord w16 w15 w7 w2).toNat =
      (w16.toNat + (smallSigma0 w15).toNat + w7.toNat + (smallSigma1 w2).toNat) % 2^32 := by
  simp only [scheduleWord, UInt32.toNat_add, Nat.mod_add_mod]

theorem schedule_expands (read : Fin 16 → UInt32) (i : Nat) :
    let words := schedulePrefix read i
    (schedulePrefix read (i + 1))[16 + i] =
      scheduleWord words[i] words[i + 1] words[i + 9] words[i + 14] := by
  exact Vector.getElem_push_eq

theorem schedule_keeps_prefix (read : Fin 16 → UInt32) (i j : Nat) (h : j < 16 + i) :
    (schedulePrefix read (i + 1))[j] = (schedulePrefix read i)[j] := by
  exact Vector.getElem_push_lt h

theorem schedule_initial_words (read : Fin 16 → UInt32) (i : Fin 16) :
    (schedulePrefix read 0)[i.val] = read i := by
  exact Vector.getElem_ofFn _

private def stepAt (words : Vector UInt32 64) (s : State) (i : Nat) : State :=
  step s constants[i]! words[i]!

private theorem roundScan_fold (words : Vector UInt32 64) (i fuel : Nat) (bound : i + fuel ≤ 64)
    (s : State) :
    roundScan words i fuel bound s.a s.b s.c s.d s.e s.f s.g s.h =
      (List.range' i fuel).foldl (stepAt words) s := by
  induction fuel generalizing i s with
  | zero => cases s; rfl
  | succ fuel ih =>
    have hi : i < 64 := by omega
    rw [roundScan, ih, List.range'_succ, List.foldl_cons]
    cases s
    simp [stepAt, getElem!_pos constants i hi, getElem!_pos words i hi]

theorem sixtyFourRounds (s : State) (words : Vector UInt32 64) :
    rounds s words = (List.range' 0 64).foldl (stepAt words) s :=
  roundScan_fold words 0 64 (by decide) s

theorem round_mod32 (s : State) (k w : UInt32) :
    let t1 := s.h.toNat + (bigSigma1 s.e).toNat + (choose s.e s.f s.g).toNat + k.toNat + w.toNat
    let t2 := (bigSigma0 s.a).toNat + (majority s.a s.b s.c).toNat
    (step s k w).a.toNat = (t1 + t2) % 2^32 ∧
    (step s k w).e.toNat = (s.d.toNat + t1) % 2^32 ∧
    (step s k w).b = s.a ∧ (step s k w).c = s.b ∧ (step s k w).d = s.c ∧
    (step s k w).f = s.e ∧ (step s k w).g = s.f ∧ (step s k w).h = s.g := by
  simp [step, Nat.mod_add_mod, Nat.add_mod_mod]

theorem feed_forward_mod32 (s t : State) :
    (stateWords (feedForward s t)).map UInt32.toNat =
      (stateWords s).zipWith (fun x y => (x.toNat + y.toNat) % 2^32) (stateWords t) := by
  simp [stateWords, feedForward]

theorem padding_layout (length : Nat) :
    let remaining := length % 64
    let tailSize := paddedTailSize remaining
    let zeros := tailSize - remaining - 9
    (tailSize = 64 ∨ tailSize = 128) ∧
    remaining + 1 + zeros + 8 = tailSize ∧
    (length + 1 + zeros) % 64 = 56 ∧ zeros < 64 := by
  grind [paddedTailSize]

theorem tailByte_message (read : Nat → UInt8) (length offset : Nat) (h : offset < length % 64) :
    tailByte read length (length % 64) offset = read (length - length % 64 + offset) := by
  grind [tailByte]

theorem tailByte_marker (read : Nat → UInt8) (length : Nat) :
    tailByte read length (length % 64) (length % 64) = 0x80 := by
  grind [tailByte]

theorem tailByte_zero (read : Nat → UInt8) (length offset : Nat)
    (afterMarker : length % 64 < offset)
    (beforeLength : offset < paddedTailSize (length % 64) - 8) :
    tailByte read length (length % 64) offset = 0 := by
  grind [tailByte]

theorem tailByte_length (read : Nat → UInt8) (length : Nat) (i : Fin 8) :
    tailByte read length (length % 64) (paddedTailSize (length % 64) - 8 + i.val) =
      lengthByte (encodeLength length) i.val := by
  grind [tailByte, paddedTailSize]

theorem length_word (length : Nat) : (encodeLength length).toNat = (length * 8) % 2^64 :=
  UInt64.toNat_ofNat'

theorem length_big_endian (bits : UInt64) :
    ((lengthByte bits 0).toBitVec ++ (lengthByte bits 1).toBitVec ++
      (lengthByte bits 2).toBitVec ++ (lengthByte bits 3).toBitVec ++
      (lengthByte bits 4).toBitVec ++ (lengthByte bits 5).toBitVec ++
      (lengthByte bits 6).toBitVec ++ (lengthByte bits 7).toBitVec) = bits.toBitVec := by
  ext i
  simp [lengthByte]
  grind

theorem word_big_endian (word : UInt32) :
    (encodeWord word).map UInt8.toBitVec =
      [word.toBitVec.extractLsb' 24 8, word.toBitVec.extractLsb' 16 8,
       word.toBitVec.extractLsb' 8 8, word.toBitVec.extractLsb' 0 8] := by
  simp only [encodeWord, List.map_cons, List.map_nil, List.cons.injEq, and_true]
  refine ⟨?_, ?_, ?_, ?_⟩ <;> (ext i; simp)

theorem digest_output_size (s : State) : (digestBytes s).length = 32 := by
  simp [digestBytes, stateWords, encodeWord]

end ParserProofs.FileFingerprintSHA256

set_option warningAsError true

namespace ParserProofs.FingerprintIDNormalization

structure NormalizedExpr where
  isInvalid : Bool
  number : Nat
  isFirst : Bool
  deriving Repr, DecidableEq

structure NormalizedLabel where
  number : Nat
  isFirst : Bool
  deriving Repr, DecidableEq

structure Normalization where
  exprs : List NormalizedExpr
  labels : List NormalizedLabel
  deriving Repr, DecidableEq

def parseWords : List UInt8 → Nat → List Nat
  | _, 0 => []
  | b0 :: b1 :: b2 :: b3 :: rest, count + 1 =>
    (b0.toNat + b1.toNat * 256 + b2.toNat * 65536 + b3.toNat * 16777216) :: parseWords rest count
  | _, _ + 1 => []

def dropBytes (bytes : List UInt8) : Nat → List UInt8
  | 0 => bytes
  | count + 1 => dropBytes bytes.tail count

def normalizeExprEvents : List Nat → List Nat → List NormalizedExpr
  | [], _ => []
  | raw :: rest, seen =>
    if raw == 4294967295 then
      ⟨true, 0, false⟩ :: normalizeExprEvents rest seen
    else if seen.contains raw then
      ⟨false, seen.idxOf raw, false⟩ :: normalizeExprEvents rest seen
    else
      ⟨false, seen.length, true⟩ :: normalizeExprEvents rest (seen ++ [raw])

private def SeenMapInv (seen : List Nat) (m : Std.HashMap Nat Nat) : Prop :=
  ∀ x, m[x]? = if seen.contains x then some (seen.idxOf x) else none

private def buildSeenMap : List Nat → Nat → Std.HashMap Nat Nat → Std.HashMap Nat Nat
  | [], _, m => m
  | x :: rest, i, m =>
    let m' := if m.contains x then m else m.insert x i
    buildSeenMap rest (i + 1) m'

private def normalizeExprEventsFastGo :
    List Nat → Std.HashMap Nat Nat → Nat → List NormalizedExpr → List NormalizedExpr
  | [], _, _, acc => acc.reverse
  | raw :: rest, seen, nextId, acc =>
    if raw == 4294967295 then
      normalizeExprEventsFastGo rest seen nextId (⟨true, 0, false⟩ :: acc)
    else
      match seen[raw]? with
      | some idx => normalizeExprEventsFastGo rest seen nextId (⟨false, idx, false⟩ :: acc)
      | none =>
        normalizeExprEventsFastGo rest (seen.insert raw nextId) (nextId + 1) (⟨false, nextId, true⟩ :: acc)

private def normalizeExprEventsFast (events seen : List Nat) : List NormalizedExpr :=
  normalizeExprEventsFastGo events (buildSeenMap seen 0 {}) seen.length []

private theorem idxOf_append_not_mem (xs ys : List Nat) (a : Nat) (h : a ∉ xs) :
    (xs ++ ys).idxOf a = xs.length + ys.idxOf a := by
  induction xs with
  | nil => simp
  | cons x rest ih =>
    have hne : x ≠ a := fun heq => h (by simp [heq])
    have hrest : a ∉ rest := fun hm => h (by simp [hm])
    simp [List.idxOf_cons, hne, ih hrest, Nat.add_right_comm, Nat.add_assoc]

private theorem idxOf_append_mem (xs ys : List Nat) (a : Nat) (h : a ∈ xs) :
    (xs ++ ys).idxOf a = xs.idxOf a := by
  induction xs with
  | nil => cases h
  | cons x rest ih =>
    by_cases hxa : x = a
    · subst hxa
      simp
    · have hrest : a ∈ rest := by simpa [Ne.symm hxa] using h
      simp [List.idxOf_cons, hxa, ih hrest]

private theorem seenMapInv_append {seen : List Nat} {m : Std.HashMap Nat Nat} {raw : Nat}
    (hinv : SeenMapInv seen m) (hnot : seen.contains raw = false) :
    SeenMapInv (seen ++ [raw]) (m.insert raw seen.length) := by
  intro x
  rw [Std.HashMap.getElem?_insert]
  by_cases heq : raw == x
  · have hrx : raw = x := eq_of_beq heq
    subst hrx
    have hnotmem : raw ∉ seen := by simpa using hnot
    simp [idxOf_append_not_mem seen [raw] raw hnotmem]
  · have hne : x ≠ raw := fun h => heq (by simp [h])
    simp only [heq, Bool.false_eq_true, ↓reduceIte, hinv x]
    by_cases hmem : x ∈ seen
    · simp [hmem, idxOf_append_mem seen [raw] x hmem]
    · simp [hmem, hne]

private theorem seenMapInv_append_mem {seen : List Nat} {m : Std.HashMap Nat Nat} {raw : Nat}
    (hinv : SeenMapInv seen m) (hmem : seen.contains raw = true) :
    SeenMapInv (seen ++ [raw]) m := by
  intro x
  rw [hinv x]
  by_cases hxin : x ∈ seen
  · simp [hxin, idxOf_append_mem seen [raw] x hxin]
  · have hne : x ≠ raw := fun h => hxin (by simpa [h] using hmem)
    simp [hxin, hne]

private theorem buildSeenMap_inv (xs seen : List Nat) (m : Std.HashMap Nat Nat)
    (hinv : SeenMapInv seen m) :
    SeenMapInv (seen ++ xs) (buildSeenMap xs seen.length m) := by
  induction xs generalizing seen m with
  | nil => simpa [buildSeenMap] using hinv
  | cons x rest ih =>
    have hstep : SeenMapInv (seen ++ [x]) (if m.contains x then m else m.insert x seen.length) := by
      have hm : m.contains x = seen.contains x := by
        have hx := hinv x
        rw [Std.HashMap.contains_eq_isSome_getElem?, hx]
        cases seen.contains x <;> rfl
      rw [hm]
      cases hc : seen.contains x
      · exact seenMapInv_append hinv hc
      · exact seenMapInv_append_mem hinv hc
    have hlen : (seen ++ [x]).length = seen.length + 1 := by simp
    have h := ih (seen ++ [x]) (if m.contains x then m else m.insert x seen.length) hstep
    simpa [buildSeenMap, hlen, List.append_assoc] using h

private theorem normalizeExprEventsFastGo_eq (events seen : List Nat)
    (m : Std.HashMap Nat Nat) (acc : List NormalizedExpr) (hinv : SeenMapInv seen m) :
    normalizeExprEventsFastGo events m seen.length acc =
      acc.reverse ++ normalizeExprEvents events seen := by
  induction events generalizing seen m acc with
  | nil => simp [normalizeExprEventsFastGo, normalizeExprEvents]
  | cons raw rest ih =>
    rw [normalizeExprEventsFastGo, normalizeExprEvents]
    by_cases hinv_raw : raw == 4294967295
    · simp only [hinv_raw, ↓reduceIte]
      simpa [List.append_assoc] using ih seen m (⟨true, 0, false⟩ :: acc) hinv
    · simp only [hinv_raw, Bool.false_eq_true, ↓reduceIte, hinv raw]
      cases hc : seen.contains raw
      · simp only [Bool.false_eq_true, ↓reduceIte]
        have hstep := seenMapInv_append hinv hc
        have hlen : (seen ++ [raw]).length = seen.length + 1 := by simp
        have h := ih (seen ++ [raw]) (m.insert raw seen.length) (⟨false, seen.length, true⟩ :: acc) hstep
        simpa [hlen, List.append_assoc] using h
      · simp only [↓reduceIte]
        simpa [List.append_assoc] using ih seen m (⟨false, seen.idxOf raw, false⟩ :: acc) hinv

@[csimp] private theorem normalizeExprEvents_eq_fast :
    @normalizeExprEvents = @normalizeExprEventsFast := by
  funext events seen
  have hinv : SeenMapInv seen (buildSeenMap seen 0 {}) := by
    have hempty : SeenMapInv [] ({} : Std.HashMap Nat Nat) := by
      intro x
      simp
    simpa using buildSeenMap_inv seen [] {} hempty
  symm
  simpa [normalizeExprEventsFast] using normalizeExprEventsFastGo_eq events seen _ [] hinv

def normalizeLabelEvents : List Nat → List Nat → List NormalizedLabel
  | [], _ => []
  | raw :: rest, seen =>
    if seen.contains raw then
      ⟨seen.idxOf raw, false⟩ :: normalizeLabelEvents rest seen
    else
      ⟨seen.length, true⟩ :: normalizeLabelEvents rest (seen ++ [raw])

private def LabelSeenMapInv (seen : List Nat) (m : Std.HashMap Nat Nat) : Prop :=
  ∀ x, m[x]? = if seen.contains x then some (seen.idxOf x) else none

private def buildLabelSeenMap : List Nat → Nat → Std.HashMap Nat Nat → Std.HashMap Nat Nat
  | [], _, m => m
  | x :: rest, i, m =>
    let m' := if m.contains x then m else m.insert x i
    buildLabelSeenMap rest (i + 1) m'

private def normalizeLabelEventsFastGo :
    List Nat → Std.HashMap Nat Nat → Nat → List NormalizedLabel → List NormalizedLabel
  | [], _, _, acc => acc.reverse
  | raw :: rest, seen, nextId, acc =>
    match seen[raw]? with
    | some idx => normalizeLabelEventsFastGo rest seen nextId (⟨idx, false⟩ :: acc)
    | none =>
      normalizeLabelEventsFastGo rest (seen.insert raw nextId) (nextId + 1) (⟨nextId, true⟩ :: acc)

private def normalizeLabelEventsFast (events seen : List Nat) : List NormalizedLabel :=
  normalizeLabelEventsFastGo events (buildLabelSeenMap seen 0 {}) seen.length []

private theorem labelIdxOf_append_not_mem (xs ys : List Nat) (a : Nat) (h : a ∉ xs) :
    (xs ++ ys).idxOf a = xs.length + ys.idxOf a := by
  induction xs with
  | nil => simp
  | cons x rest ih =>
    have hne : x ≠ a := fun heq => h (by simp [heq])
    have hrest : a ∉ rest := fun hm => h (by simp [hm])
    simp [List.idxOf_cons, hne, ih hrest, Nat.add_right_comm, Nat.add_assoc]

private theorem labelIdxOf_append_mem (xs ys : List Nat) (a : Nat) (h : a ∈ xs) :
    (xs ++ ys).idxOf a = xs.idxOf a := by
  induction xs with
  | nil => cases h
  | cons x rest ih =>
    by_cases hxa : x = a
    · subst hxa
      simp
    · have hrest : a ∈ rest := by simpa [Ne.symm hxa] using h
      simp [List.idxOf_cons, hxa, ih hrest]

private theorem labelSeenMapInv_append {seen : List Nat} {m : Std.HashMap Nat Nat} {raw : Nat}
    (hinv : LabelSeenMapInv seen m) (hnot : seen.contains raw = false) :
    LabelSeenMapInv (seen ++ [raw]) (m.insert raw seen.length) := by
  intro x
  rw [Std.HashMap.getElem?_insert]
  by_cases heq : raw == x
  · have hrx : raw = x := eq_of_beq heq
    subst hrx
    have hnotmem : raw ∉ seen := by simpa using hnot
    simp [labelIdxOf_append_not_mem seen [raw] raw hnotmem]
  · have hne : x ≠ raw := fun h => heq (by simp [h])
    simp only [heq, Bool.false_eq_true, ↓reduceIte, hinv x]
    by_cases hmem : x ∈ seen
    · simp [hmem, labelIdxOf_append_mem seen [raw] x hmem]
    · simp [hmem, hne]

private theorem labelSeenMapInv_append_mem {seen : List Nat} {m : Std.HashMap Nat Nat} {raw : Nat}
    (hinv : LabelSeenMapInv seen m) (hmem : seen.contains raw = true) :
    LabelSeenMapInv (seen ++ [raw]) m := by
  intro x
  rw [hinv x]
  by_cases hxin : x ∈ seen
  · simp [hxin, labelIdxOf_append_mem seen [raw] x hxin]
  · have hne : x ≠ raw := fun h => hxin (by simpa [h] using hmem)
    simp [hxin, hne]

private theorem buildLabelSeenMap_inv (xs seen : List Nat) (m : Std.HashMap Nat Nat)
    (hinv : LabelSeenMapInv seen m) :
    LabelSeenMapInv (seen ++ xs) (buildLabelSeenMap xs seen.length m) := by
  induction xs generalizing seen m with
  | nil => simpa [buildLabelSeenMap] using hinv
  | cons x rest ih =>
    have hstep : LabelSeenMapInv (seen ++ [x]) (if m.contains x then m else m.insert x seen.length) := by
      have hm : m.contains x = seen.contains x := by
        have hx := hinv x
        rw [Std.HashMap.contains_eq_isSome_getElem?, hx]
        cases seen.contains x <;> rfl
      rw [hm]
      cases hc : seen.contains x
      · exact labelSeenMapInv_append hinv hc
      · exact labelSeenMapInv_append_mem hinv hc
    have hlen : (seen ++ [x]).length = seen.length + 1 := by simp
    have h := ih (seen ++ [x]) (if m.contains x then m else m.insert x seen.length) hstep
    simpa [buildLabelSeenMap, hlen, List.append_assoc] using h

private theorem normalizeLabelEventsFastGo_eq (events seen : List Nat)
    (m : Std.HashMap Nat Nat) (acc : List NormalizedLabel) (hinv : LabelSeenMapInv seen m) :
    normalizeLabelEventsFastGo events m seen.length acc =
      acc.reverse ++ normalizeLabelEvents events seen := by
  induction events generalizing seen m acc with
  | nil => simp [normalizeLabelEventsFastGo, normalizeLabelEvents]
  | cons raw rest ih =>
    rw [normalizeLabelEventsFastGo, normalizeLabelEvents, hinv raw]
    cases hc : seen.contains raw
    · simp only [Bool.false_eq_true, ↓reduceIte]
      have hstep := labelSeenMapInv_append hinv hc
      have hlen : (seen ++ [raw]).length = seen.length + 1 := by simp
      have h := ih (seen ++ [raw]) (m.insert raw seen.length) (⟨seen.length, true⟩ :: acc) hstep
      simpa [hlen, List.append_assoc] using h
    · simp only [↓reduceIte]
      simpa [List.append_assoc] using ih seen m (⟨seen.idxOf raw, false⟩ :: acc) hinv

@[csimp] private theorem normalizeLabelEvents_eq_fast :
    @normalizeLabelEvents = @normalizeLabelEventsFast := by
  funext events seen
  have hinv : LabelSeenMapInv seen (buildLabelSeenMap seen 0 {}) := by
    have hempty : LabelSeenMapInv [] ({} : Std.HashMap Nat Nat) := by
      intro x
      simp
    simpa using buildLabelSeenMap_inv seen [] {} hempty
  symm
  simpa [normalizeLabelEventsFast] using normalizeLabelEventsFastGo_eq events seen _ [] hinv

def normalize (exprs labels : List Nat) : Normalization :=
  ⟨normalizeExprEvents exprs [], normalizeLabelEvents labels []⟩

theorem same_id_gets_same_expr_number_instance :
    normalize [7, 9, 7] [] = ⟨[⟨false,0,true⟩, ⟨false,1,true⟩, ⟨false,0,false⟩], []⟩ := by
  decide

theorem expr_and_label_series_are_independent_instance :
    normalize [5] [5] = ⟨[⟨false,0,true⟩], [⟨0,true⟩]⟩ := by
  decide

theorem invalid_expr_is_not_numbered_instance :
    normalize [4294967295, 3, 4294967295, 3] [] =
      ⟨[⟨true,0,false⟩, ⟨false,0,true⟩, ⟨true,0,false⟩, ⟨false,0,false⟩], []⟩ := by
  decide

theorem repeated_label_uses_first_number_instance :
    normalize [] [2, 4, 2] = ⟨[], [⟨0,true⟩, ⟨1,true⟩, ⟨0,false⟩]⟩ := by
  decide

end ParserProofs.FingerprintIDNormalization
