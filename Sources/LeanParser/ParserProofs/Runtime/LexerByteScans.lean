set_option warningAsError true

namespace ParserProofs.Runtime.LexerByteScans

structure SmallByteSlice where
  count : Nat
  first : UInt8
  second : UInt8
  third : UInt8
  fourth : UInt8
  fifth : UInt8

def SmallByteSlice.byteAt (input : SmallByteSlice) (index : Nat) : Option UInt8 :=
  if index ≥ input.count then none
  else
    match index with
    | 0 => some input.first
    | 1 => some input.second
    | 2 => some input.third
    | 3 => some input.fourth
    | 4 => some input.fifth
    | _ => none

def hexDigitValue (byte : UInt8) : Option (Fin 16) :=
  let value := byte.toNat
  if h : 48 ≤ value ∧ value ≤ 57 then
    some ⟨value - 48, by omega⟩
  else if h : 65 ≤ value ∧ value ≤ 70 then
    some ⟨value - 55, by omega⟩
  else if h : 97 ≤ value ∧ value ≤ 102 then
    some ⟨value - 87, by omega⟩
  else
    none

structure UnicodeEscapeResult (input : SmallByteSlice) where
  codeUnit : Fin 65536
  available : 5 ≤ input.count

def scanUnicodeEscape (input : SmallByteSlice) : Option (UnicodeEscapeResult input) := do
  if enough : 5 ≤ input.count then
    let prefixByte ← input.byteAt 0
    if prefixByte.toNat != 117 then none
    let byte0 ← input.byteAt 1
    let byte1 ← input.byteAt 2
    let byte2 ← input.byteAt 3
    let byte3 ← input.byteAt 4
    let digit0 ← hexDigitValue byte0
    let digit1 ← hexDigitValue byte1
    let digit2 ← hexDigitValue byte2
    let digit3 ← hexDigitValue byte3
    let value := digit0.val * 4096 + digit1.val * 256 + digit2.val * 16 + digit3.val
    if h : value < 65536 then
      some ⟨⟨value, h⟩, enough⟩
    else
      none
  else
    none

inductive UTF8Width where
  | one
  | two
  | three
  | four
  deriving DecidableEq, Repr

def UTF8Width.byteCount : UTF8Width → Nat
  | .one => 1
  | .two => 2
  | .three => 3
  | .four => 4

def UTF8Width.minimumScalar : UTF8Width → Nat
  | .one => 0
  | .two => 128
  | .three => 2048
  | .four => 65536

def leadingWidth (byte : UInt8) : Option UTF8Width :=
  let value := byte.toNat
  if value ≤ 127 then some .one
  else if 194 ≤ value ∧ value ≤ 223 then some .two
  else if 224 ≤ value ∧ value ≤ 239 then some .three
  else if 240 ≤ value ∧ value ≤ 244 then some .four
  else none

def initialValue (leading : UInt8) (width : UTF8Width) : Nat :=
  match width with
  | .one => leading.toNat
  | .two => leading.toNat - 192
  | .three => leading.toNat - 224
  | .four => leading.toNat - 240

def continuationValue (byte : UInt8) : Option Nat :=
  if 128 ≤ byte.toNat ∧ byte.toNat ≤ 191 then
    some (byte.toNat - 128)
  else
    none

def decodeUTF8Value (input : SmallByteSlice) (width : UTF8Width) : Option Nat := do
  let initial := initialValue input.first width
  match width with
  | .one => pure initial
  | .two => do
    let byte1 ← input.byteAt 1
    let part1 ← continuationValue byte1
    pure (initial * 64 + part1)
  | .three => do
    let byte1 ← input.byteAt 1
    let byte2 ← input.byteAt 2
    let part1 ← continuationValue byte1
    let part2 ← continuationValue byte2
    pure (initial * 4096 + part1 * 64 + part2)
  | .four => do
    let byte1 ← input.byteAt 1
    let byte2 ← input.byteAt 2
    let byte3 ← input.byteAt 3
    let part1 ← continuationValue byte1
    let part2 ← continuationValue byte2
    let part3 ← continuationValue byte3
    pure (initial * 262144 + part1 * 4096 + part2 * 64 + part3)

abbrev IsUnicodeScalar (value : Nat) : Prop :=
  value ≤ 1114111 ∧ (value < 55296 ∨ 57343 < value)

structure UTF8ScalarResult (input : SmallByteSlice) where
  scalar : Nat
  width : UTF8Width
  scalarIsValid : IsUnicodeScalar scalar
  bytesAvailable : width.byteCount ≤ input.count

def scanUTF8Scalar (input : SmallByteSlice) : Option (UTF8ScalarResult input) := do
  if input.count == 0 then none
  let width ← leadingWidth input.first
  if enough : width.byteCount ≤ input.count then
    let scalar ← decodeUTF8Value input width
    if scalar < width.minimumScalar then none
    if valid : IsUnicodeScalar scalar then
      some ⟨scalar, width, valid, enough⟩
    else
      none
  else
    none

theorem unicodeEscapeResultReadsFiveBytes (input : SmallByteSlice) (result : UnicodeEscapeResult input) :
    5 ≤ input.count :=
  result.available

theorem unicodeEscapeResultIsOneUTF16CodeUnit (input : SmallByteSlice) (result : UnicodeEscapeResult input) :
    result.codeUnit.val < 65536 :=
  result.codeUnit.isLt

theorem utf8WidthIsOneThroughFour (width : UTF8Width) : 1 ≤ width.byteCount ∧ width.byteCount ≤ 4 := by
  cases width <;> decide

theorem utf8ResultReadsItsWidth (input : SmallByteSlice) (result : UTF8ScalarResult input) :
    result.width.byteCount ≤ input.count :=
  result.bytesAvailable

theorem utf8ResultIsUnicodeScalar (input : SmallByteSlice) (result : UTF8ScalarResult input) :
    IsUnicodeScalar result.scalar :=
  result.scalarIsValid

def encodeScan (scalar width : Nat) : UInt64 :=
  (scalar * 8 + width).toUInt64

@[export kswiftk_lean_scan_unicode_escape]
def scanUnicodeEscapeFrom (count first second third fourth fifth : UInt8) : UInt64 :=
  let input : SmallByteSlice := ⟨count.toNat, first, second, third, fourth, fifth⟩
  match scanUnicodeEscape input with
  | none => 0
  | some result => encodeScan result.codeUnit.val 5

@[export kswiftk_lean_scan_utf8_scalar]
def scanUTF8ScalarFrom (count first second third fourth fifth : UInt8) : UInt64 :=
  let input : SmallByteSlice := ⟨count.toNat, first, second, third, fourth, fifth⟩
  match scanUTF8Scalar input with
  | none => 0
  | some result => encodeScan result.scalar result.width.byteCount

end ParserProofs.Runtime.LexerByteScans
