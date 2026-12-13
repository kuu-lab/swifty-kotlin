import ParserProofs.MetadataConstBase64
import ParserProofs.MetadataConstDecimal
import Init.Data.String.Extra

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
