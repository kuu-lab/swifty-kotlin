import Init.Omega
import Init.Data.SInt.Lemmas
import Init.Data.String.Extra
import Init.Data.List.Find
import Init.Data.UInt.Lemmas
import Std.Data.HashMap.Lemmas

/-! Compact metadata record words and string-table encoding. -/

section
namespace ParserProofs.CompactMetadataRecord

abbrev wordCount : Nat := 10
def entrySize : Nat := wordCount * 8

structure WireRecord where
  word0 : UInt64
  word1 : UInt64
  word2 : UInt64
  word3 : UInt64
  word4 : UInt64
  word5 : UInt64
  word6 : UInt64
  word7 : UInt64
  word8 : UInt64
  word9 : UInt64

def WireRecord.words (wire : WireRecord) : List UInt64 :=
  [wire.word0, wire.word1, wire.word2, wire.word3, wire.word4,
    wire.word5, wire.word6, wire.word7,
    wire.word8, wire.word9]

def pack (low high : UInt32) : UInt64 :=
  low.toUInt64 ||| (high.toUInt64 <<< 32)

def low32 (word : UInt64) : UInt32 := word.toUInt32
def high32 (word : UInt64) : UInt32 := (word >>> 32).toUInt32

-- ABI tags use Swift-side alphabetical order. The values below are v3 wire IDs.
def kindCodes : List UInt32 := [5, 11, 1, 8, 4, 10, 7, 2, 15, 14, 3, 0, 9, 6, 12, 13]
def visibilityCodes : List UInt32 := [2, 1, 3, 0]

def kindToWire (tag : UInt32) : UInt32 := kindCodes[tag.toNat]?.getD 0
def visibilityToWire (tag : UInt32) : UInt32 := visibilityCodes[tag.toNat]?.getD 0

def kindFromWire (id : UInt32) : Option Nat := kindCodes.idxOf? id
def visibilityFromWire (id : UInt32) : Option Nat := visibilityCodes.idxOf? id

abbrev absent : UInt64 := 0xffffffffffffffff

def optionalToWire (id : UInt64) : UInt32 :=
  if id == absent then 0 else id.toUInt32

def optionalFromWire (id : UInt32) : UInt64 :=
  if id == 0 then absent else id.toUInt64

def setterBits (tag : UInt64) : UInt32 :=
  if tag == absent then 0 else (visibilityToWire tag.toUInt32 + 1) <<< 18

def setterFromFlags (flags : UInt32) : Option UInt64 :=
  let id := (flags >>> 18) &&& 7
  if id == 0 then some absent else (visibilityFromWire (id - 1)).map Nat.toUInt64

def endOffset (offset length : UInt64) : Nat := offset.toNat + length.toNat

def bodyRangeValid (offset length bodySize : UInt64) : Bool :=
  length != 0 && endOffset offset length ≤ bodySize.toNat

end ParserProofs.CompactMetadataRecord
end

section
namespace ParserProofs.CompactMetadataStrings

structure Entry where
  key : String
  utf8 : ByteArray

structure Table where
  ids : Std.HashMap String Nat
  entries : Array ByteArray

def initial : Table :=
  ⟨(∅ : Std.HashMap String Nat).insert "" 0, #[ByteArray.empty]⟩

def intern (table : Table) (value : Option Entry) : Option Nat × Table :=
  match value with
  | none => (none, table)
  | some entry =>
    match table.ids[entry.key]? with
    | some index => (some index, table)
    | none =>
      let index := table.entries.size
      (some index, ⟨table.ids.insert entry.key index, table.entries.push entry.utf8⟩)

def wireIndex (index : Option Nat) : Nat := index.getD 0

@[simp] theorem absent (table : Table) : intern table none = (none, table) := rfl

theorem presentEmpty (table : Table) (h : table.ids[""]? = some 0) :
    intern table (some ⟨"", ByteArray.empty⟩) = (some 0, table) := by
  simp [intern, h]

theorem initialEmpty : initial.ids[""]? = some 0 := by
  simp [initial]

theorem wireSentinel : wireIndex none = wireIndex (some 0) := rfl

theorem duplicate (table : Table) (entry : Entry) (index : Nat)
    (h : table.ids[entry.key]? = some index) :
    intern table (some entry) = (some index, table) := by
  simp [intern, h]

theorem firstOccurrence (table : Table) (entry : Entry)
    (h : table.ids[entry.key]? = none) :
    let (index, next) := intern table (some entry)
    index = some table.entries.size ∧ next.ids[entry.key]? = index ∧
      next.entries.toList = table.entries.toList ++ [entry.utf8] := by
  simp [intern, h]

theorem preservesKnownIndex (table : Table) (value : Option Entry) (key : String)
    (index : Nat) (known : table.ids[key]? = some index) :
    (intern table value).2.ids[key]? = some index := by
  cases value with
  | none => exact known
  | some entry =>
    cases h : table.ids[entry.key]? with
    | some found => simp [intern, h, known]
    | none =>
      have different : entry.key ≠ key := by
        intro same
        rw [same, known] at h
        contradiction
      simp [intern, h, Std.HashMap.getElem?_insert, different, known]

def lengthPrefix (length : Nat) : ByteArray :=
  ⟨#[UInt8.ofNat length, UInt8.ofNat (length / 256),
     UInt8.ofNat (length / 65536), UInt8.ofNat (length / 16777216)]⟩

def readLength (bytes : ByteArray) (offset : Nat) : Nat :=
  bytes[offset]!.toNat + bytes[offset + 1]!.toNat * 256 +
    bytes[offset + 2]!.toNat * 65536 + bytes[offset + 3]!.toNat * 16777216

def encodeEntry (utf8 : ByteArray) : ByteArray := lengthPrefix utf8.size ++ utf8

def encodeTable (table : Table) : ByteArray :=
  table.entries.foldl (fun bytes utf8 => bytes ++ encodeEntry utf8) ByteArray.empty

theorem prefixIsUTF8ByteLength (utf8 : ByteArray) (h : utf8.size < 2^32) :
    readLength (lengthPrefix utf8.size) 0 = utf8.size := by
  let n := utf8.size
  change (UInt8.ofNat n).toNat + (UInt8.ofNat (n / 256)).toNat * 256 +
    (UInt8.ofNat (n / 65536)).toNat * 65536 +
    (UInt8.ofNat (n / 16777216)).toNat * 16777216 = n
  simp
  omega

theorem appendOnFirstOccurrence (table : Table) (entry : Entry)
    (h : table.ids[entry.key]? = none) :
    encodeTable (intern table (some entry)).2 = encodeTable table ++ encodeEntry entry.utf8 := by
  simp only [intern, h, encodeTable, ← Array.foldl_toList]
  rw [Array.push_eq_append, Array.toList_append, List.foldl_append]
  rfl

theorem reuseKeepsTableBytes (table : Table) (entry : Entry) (index : Nat)
    (h : table.ids[entry.key]? = some index) :
    encodeTable (intern table (some entry)).2 = encodeTable table := by
  rw [duplicate table entry index h]

end ParserProofs.CompactMetadataStrings
end

section

/- Original module: MetadataConstantEncoding. -/

/-! Wire codecs and proofs for Kotlin metadata constant values. -/

namespace ParserProofs.MetadataConstBase64

private def pad : UInt8 := 61

private def alphabet (n : UInt8) : UInt8 :=
  if n < 26 then n + 65
  else if n < 52 then n + 71
  else if n < 62 then n - 4
  else if n = 62 then 43 else 47

private def sextet (byte : UInt8) : Option UInt8 :=
  if 65 ≤ byte ∧ byte ≤ 90 then some (byte - 65)
  else if 97 ≤ byte ∧ byte ≤ 122 then some (byte - 71)
  else if 48 ≤ byte ∧ byte ≤ 57 then some (byte + 4)
  else if byte = 43 then some 62
  else if byte = 47 then some 63
  else none

private def first (a : UInt8) : UInt8 := a >>> 2
private def second (a b : UInt8) : UInt8 := ((a &&& 3) <<< 4) ||| (b >>> 4)
private def third (b c : UInt8) : UInt8 := ((b &&& 15) <<< 2) ||| (c >>> 6)
private def fourth (c : UInt8) : UInt8 := c &&& 63

private def byte1 (a b : UInt8) : UInt8 := (a <<< 2) ||| (b >>> 4)
private def byte2 (b c : UInt8) : UInt8 := (b <<< 4) ||| (c >>> 2)
private def byte3 (c d : UInt8) : UInt8 := (c <<< 6) ||| d

private def encodeLoop : List UInt8 → List UInt8 → List UInt8
  | a :: b :: c :: rest, acc =>
    encodeLoop rest (alphabet (fourth c) :: alphabet (third b c) ::
      alphabet (second a b) :: alphabet (first a) :: acc)
  | [a, b], acc =>
    (pad :: alphabet (third b 0) :: alphabet (second a b) :: alphabet (first a) :: acc).reverse
  | [a], acc =>
    (pad :: pad :: alphabet (second a 0) :: alphabet (first a) :: acc).reverse
  | [], acc => acc.reverse

def encode (bytes : List UInt8) : List UInt8 := encodeLoop bytes []

-- The legacy decoder accepts surplus trailing padding and ignores unused sextet bits.
private def decodeLoop : List UInt8 → List UInt8 → Option (List UInt8)
  | [], acc => some acc.reverse
  | input@(a :: rest), acc =>
    if a == pad then
      if rest.all (· == pad) then
        if acc.isEmpty then
          if input.length ≥ 4 then some [0] else none
        else some acc.reverse
      else none
    else
      match rest with
      | b :: c :: d :: tail => do
        let x ← sextet a
        let y ← sextet b
        let acc := byte1 x y :: acc
        if c == pad || d == pad then
          if !(tail.all (· == pad)) then none else do
            let z ← if c == pad then some 0 else sextet c
            let acc := if c == pad then acc else byte2 y z :: acc
            let acc ← if d == pad then some acc else (sextet d).map (fun t => byte3 z t :: acc)
            pure acc.reverse
        else
          let z ← sextet c
          let t ← sextet d
          decodeLoop tail (byte3 z t :: byte2 y z :: acc)
      | _ => none

def decode (payload : List UInt8) : Option (List UInt8) := decodeLoop payload []

private theorem sextet_alphabet (n : UInt8) (h : n < 64) : sextet (alphabet n) = some n := by
  grind (splits := 16) [alphabet, sextet]

private theorem alphabet_ne_pad (n : UInt8) : (alphabet n == pad) = false := by
  grind [alphabet, pad]

private theorem or_lt_64 {x y : UInt8} (hx : x < 64) (hy : y < 64) : (x ||| y) < 64 := by
  change (x ||| y).toNat < 64
  rw [UInt8.toNat_or]
  exact Nat.or_lt_two_pow (show x.toNat < 2 ^ 6 from hx) (show y.toNat < 2 ^ 6 from hy)

private theorem sextet_first (a : UInt8) : sextet (alphabet (first a)) = some (first a) :=
  sextet_alphabet _ (by
    change (a >>> 2).toNat < 64
    have := a.toNat_lt
    simp [UInt8.toNat_shiftRight, Nat.shiftRight_eq_div_pow]
    omega)

private theorem sextet_second (a b : UInt8) : sextet (alphabet (second a b)) = some (second a b) :=
  sextet_alphabet _ (by
    unfold second
    apply or_lt_64
    · change (((a &&& 3) <<< 4)).toNat < 64
      have h3 : (a.toNat &&& 3) ≤ 3 := Nat.and_le_right
      simp [UInt8.toNat_shiftLeft, UInt8.toNat_and, Nat.shiftLeft_eq]
      omega
    · change (b >>> 4).toNat < 64
      have := b.toNat_lt
      simp [UInt8.toNat_shiftRight, Nat.shiftRight_eq_div_pow]
      omega)

private theorem sextet_third (b c : UInt8) : sextet (alphabet (third b c)) = some (third b c) :=
  sextet_alphabet _ (by
    unfold third
    apply or_lt_64
    · change (((b &&& 15) <<< 2)).toNat < 64
      have h15 : (b.toNat &&& 15) ≤ 15 := Nat.and_le_right
      simp [UInt8.toNat_shiftLeft, UInt8.toNat_and, Nat.shiftLeft_eq]
      omega
    · change (c >>> 6).toNat < 64
      have := c.toNat_lt
      simp [UInt8.toNat_shiftRight, Nat.shiftRight_eq_div_pow]
      omega)

private theorem sextet_fourth (c : UInt8) : sextet (alphabet (fourth c)) = some (fourth c) :=
  sextet_alphabet _ (by
    change (c &&& 63).toNat < 64
    have h63 : (c.toNat &&& 63) ≤ 63 := Nat.and_le_right
    simp [UInt8.toNat_and]
    omega)

private theorem mask3_u8_fin : ∀ j : Fin 8, (3#8).getLsbD j.val = decide (j.val < 2) := by decide
private theorem mask15_u8_fin : ∀ j : Fin 8, (15#8).getLsbD j.val = decide (j.val < 4) := by decide
private theorem mask63_u8_fin : ∀ j : Fin 8, (63#8)[j.val] = decide (j.val < 6) := by decide

private theorem mask3_u8 (i : Nat) : (3#8).getLsbD i = decide (i < 2) := by
  by_cases h : i < 8
  · exact mask3_u8_fin ⟨i, h⟩
  · have hge : 8 ≤ i := by omega
    simp [BitVec.getLsbD_of_ge _ _ hge]
    omega

private theorem mask15_u8 (i : Nat) : (15#8).getLsbD i = decide (i < 4) := by
  by_cases h : i < 8
  · exact mask15_u8_fin ⟨i, h⟩
  · have hge : 8 ≤ i := by omega
    simp [BitVec.getLsbD_of_ge _ _ hge]
    omega

private theorem mask63_u8 (i : Nat) (hi : i < 8) : (63#8)[i] = decide (i < 6) :=
  mask63_u8_fin ⟨i, hi⟩

private theorem byte1_roundTrip (a b : UInt8) : byte1 (first a) (second a b) = a := by
  apply UInt8.eq_of_toBitVec_eq
  ext i hi
  simp [byte1, first, second, mask3_u8]
  grind

private theorem byte2_roundTrip (a b c : UInt8) : byte2 (second a b) (third b c) = b := by
  apply UInt8.eq_of_toBitVec_eq
  ext i hi
  simp [byte2, second, third, mask15_u8]
  grind

private theorem byte3_roundTrip (b c : UInt8) : byte3 (third b c) (fourth c) = c := by
  apply UInt8.eq_of_toBitVec_eq
  ext i hi
  simp [byte3, third, fourth, mask63_u8]
  grind

private theorem encodeLoop_acc (bytes acc : List UInt8) :
    encodeLoop bytes acc = acc.reverse ++ encodeLoop bytes [] := by
  match bytes with
  | [] => simp [encodeLoop]
  | [a] => simp [encodeLoop, List.reverse_cons, List.append_assoc]
  | [a, b] => simp [encodeLoop, List.reverse_cons, List.append_assoc]
  | a :: b :: c :: tail =>
    simp only [encodeLoop]
    rw [encodeLoop_acc tail (_ :: _ :: _ :: _ :: acc), encodeLoop_acc tail [_, _, _, _]]
    simp [List.reverse_cons, List.append_assoc]

private theorem decodeLoop_encode (bytes acc : List UInt8) :
    decodeLoop (encode bytes) acc = some (acc.reverse ++ bytes) := by
  match bytes with
  | [] => simp [encode, encodeLoop, decodeLoop]
  | [a] =>
    simp [encode, encodeLoop, decodeLoop, List.reverse_cons, alphabet_ne_pad,
      sextet_first, sextet_second, byte1_roundTrip]
  | [a, b] =>
    simp [encode, encodeLoop, decodeLoop, List.reverse_cons, alphabet_ne_pad,
      sextet_first, sextet_second, sextet_third, byte1_roundTrip, byte2_roundTrip, List.append_assoc]
  | a :: b :: c :: tail =>
    simp only [encode, encodeLoop]
    rw [encodeLoop_acc]
    change decodeLoop (alphabet (first a) :: alphabet (second a b) :: alphabet (third b c) ::
      alphabet (fourth c) :: encode tail) acc = _
    rw [decodeLoop]
    simp only [alphabet_ne_pad, Bool.false_or, Bool.false_eq_true, ite_false, sextet_first,
      sextet_second, sextet_third, sextet_fourth]
    change decodeLoop (encode tail) (byte3 (third b c) (fourth c) ::
      byte2 (second a b) (third b c) :: byte1 (first a) (second a b) :: acc) = _
    rw [byte1_roundTrip, byte2_roundTrip, byte3_roundTrip, decodeLoop_encode tail]
    simp [List.reverse_cons, List.append_assoc]

theorem decode_encode (bytes : List UInt8) : decode (encode bytes) = some bytes := by
  simpa [decode] using decodeLoop_encode bytes []

end ParserProofs.MetadataConstBase64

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

namespace ParserProofs.MetadataConstValue

open MetadataConstDecimal

inductive Tag where
  | int | long | uint | ulong | float | double | char | bool | string
  deriving DecidableEq

def Tag.prefix : Tag → List UInt8
  | .int => [105, 58]
  | .long => [108, 58]
  | .uint => [117, 58]
  | .ulong => [117, 108, 58]
  | .float => [102, 58]
  | .double => [100, 58]
  | .char => [99, 58]
  | .bool => [98, 58]
  | .string => [115, 58]

def splitTag : List UInt8 → Option (Tag × List UInt8)
  | 105 :: 58 :: rest => some (.int, rest)
  | 108 :: 58 :: rest => some (.long, rest)
  | 117 :: 58 :: rest => some (.uint, rest)
  | 117 :: 108 :: 58 :: rest => some (.ulong, rest)
  | 102 :: 58 :: rest => some (.float, rest)
  | 100 :: 58 :: rest => some (.double, rest)
  | 99 :: 58 :: rest => some (.char, rest)
  | 98 :: 58 :: rest => some (.bool, rest)
  | 115 :: 58 :: rest => some (.string, rest)
  | _ => none

def byteArray (bytes : List UInt8) : ByteArray := ⟨bytes.toArray⟩

def UTF8 := { bytes : List UInt8 // ByteArray.validateUTF8 (byteArray bytes) }

def UTF8.validate (bytes : List UInt8) : Option UTF8 :=
  if h : ByteArray.validateUTF8 (byteArray bytes) then some ⟨bytes, h⟩ else none

-- Legacy readers strip one leading UTF-8 BOM. Double it when U+FEFF is part of the value.
private def writeText : List UInt8 → List UInt8
  | bytes@(239 :: 187 :: 191 :: _) => 239 :: 187 :: 191 :: bytes
  | bytes => bytes

private def readText : List UInt8 → List UInt8
  | 239 :: 187 :: 191 :: rest => rest
  | bytes => bytes

private theorem readText_writeText (bytes : List UInt8) : readText (writeText bytes) = bytes := by
  unfold writeText
  split
  · rfl
  · unfold readText
    split <;> simp_all

inductive Value where
  | int (value : Int64)
  | long (value : Int64)
  | uint (value : UInt64)
  | ulong (value : UInt64)
  | float (bits : UInt64)
  | double (bits : UInt64)
  | char (value : UInt32)
  | bool (value : Bool)
  | string (value : UTF8)

def Value.tag : Value → Tag
  | .int _ => .int
  | .long _ => .long
  | .uint _ => .uint
  | .ulong _ => .ulong
  | .float _ => .float
  | .double _ => .double
  | .char _ => .char
  | .bool _ => .bool
  | .string _ => .string

def encodePayload : Value → List UInt8
  | .int value | .long value => encodeSigned value
  | .uint value | .ulong value | .float value | .double value => encodeUnsigned value.toNat
  | .char value => encodeUnsigned value.toNat
  | .bool value => if value then [49] else [48]
  | .string value => MetadataConstBase64.encode (writeText value.val)

def decodePayload (tag : Tag) (payload : List UInt8) : Option Value :=
  match tag with
  | .int => (decodeSigned payload).map .int
  | .long => (decodeSigned payload).map .long
  | .uint => (decodeUnsigned (UInt64.size - 1) payload).map (.uint ∘ UInt64.ofNat)
  | .ulong => (decodeUnsigned (UInt64.size - 1) payload).map (.ulong ∘ UInt64.ofNat)
  | .float => (decodeUnsigned (UInt64.size - 1) payload).map (.float ∘ UInt64.ofNat)
  | .double => (decodeUnsigned (UInt64.size - 1) payload).map (.double ∘ UInt64.ofNat)
  | .char => (decodeUnsigned (UInt32.size - 1) payload).map (.char ∘ UInt32.ofNat)
  | .bool =>
    match payload with
    | [48] => some (.bool false)
    | [49] => some (.bool true)
    | _ => none
  | .string => do
    let bytes ← MetadataConstBase64.decode payload
    (UTF8.validate (readText bytes)).map .string

def encode (value : Value) : List UInt8 := value.tag.prefix ++ encodePayload value

def decode (encoded : List UInt8) : Option Value := do
  let (tag, payload) ← splitTag encoded
  decodePayload tag payload

theorem splitTag_prefix (tag : Tag) (payload : List UInt8) :
    splitTag (tag.prefix ++ payload) = some (tag, payload) := by
  cases tag <;> rfl

theorem decode_payload_encode (value : Value) :
    decodePayload value.tag (encodePayload value) = some value := by
  cases value with
  | int value | long value =>
    simp [Value.tag, encodePayload, decodePayload, decode_encode_signed]
  | uint value | ulong value | float value | double value =>
    have bound : value.toNat ≤ 18446744073709551615 := by have := value.toNat_lt; omega
    simp [Value.tag, encodePayload, decodePayload, decode_encode_unsigned _ _ bound]
  | char value =>
    have bound : value.toNat ≤ 4294967295 := by have := value.toNat_lt; omega
    simp [Value.tag, encodePayload, decodePayload, decode_encode_unsigned _ _ bound]
  | bool value => cases value <;> rfl
  | string value =>
    simp only [Value.tag, encodePayload, decodePayload, MetadataConstBase64.decode_encode]
    change (UTF8.validate (readText (writeText value.val))).map Value.string = _
    rw [readText_writeText]
    rcases value with ⟨bytes, valid⟩
    simp only [UTF8.validate, valid, ↓reduceDIte]
    rfl

theorem decode_encode (value : Value) : decode (encode value) = some value := by
  simp [decode, encode, splitTag_prefix, decode_payload_encode]

theorem rejects_unknown_tag (encoded : List UInt8) (h : splitTag encoded = none) :
    decode encoded = none := by simp [decode, h]

theorem rejects_invalid_payload (tag : Tag) (payload : List UInt8)
    (h : decodePayload tag payload = none) :
    decode (tag.prefix ++ payload) = none := by
  simp [decode, splitTag_prefix, h]

end ParserProofs.MetadataConstValue

end
