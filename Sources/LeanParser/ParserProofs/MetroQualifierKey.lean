set_option warningAsError true

namespace ParserProofs.MetroQualifierKey

def commaByte : UInt8 := 0x2C
def equalsByte : UInt8 := 0x3D
def minusByte : UInt8 := 0x2D
def zeroByte : UInt8 := 0x30

def digitByte (digit : Nat) : UInt8 :=
  UInt8.ofNat (0x30 + digit)

def decimalDigitsRev : Nat → List UInt8
  | 0 => [zeroByte]
  | n + 1 =>
    let rec loop (value : Nat) : List UInt8 :=
      if value < 10 then [digitByte value]
      else digitByte (value % 10) :: loop (value / 10)
    loop (n + 1)

def decimalDigits (value : Nat) : List UInt8 :=
  (decimalDigitsRev value).reverse

def ascii (byte : UInt8) : List UInt8 := [byte]

def signedDecimal (bits : Nat) (value : Nat) : List UInt8 :=
  let signBit := 2 ^ (bits - 1)
  if value ≥ signBit then
    minusByte :: decimalDigits (2 ^ bits - value)
  else
    decimalDigits value

mutual
  inductive QValue where
    | string (bytes : List UInt8)
    | int (bits : Nat)
    | long (bits : Nat)
    | float (bits : Nat)
    | double (bits : Nat)
    | boolean (value : Bool)
    | null
    | integral (bits : Nat) (tag : UInt8)
    | classType (bytes : List UInt8)
    | enumEntry (owner entry : List UInt8)
    | array (elements : List QValue)
    | annotation (descriptor : List UInt8) (elements : List QElement)
    deriving Repr

  inductive QElement where
    | mk (name : List UInt8) (value : QValue)
    deriving Repr
end

def elementName : QElement → List UInt8
  | .mk name _ => name

def readBE32Bytes (b0 b1 b2 b3 : UInt8) : Nat :=
  b0.toNat * 16777216 + b1.toNat * 65536 + b2.toNat * 256 + b3.toNat

def readBE32 : List UInt8 → Option (Nat × List UInt8)
  | b0 :: b1 :: b2 :: b3 :: rest => some (readBE32Bytes b0 b1 b2 b3, rest)
  | _ => none

def readBE64 : List UInt8 → Option (Nat × List UInt8)
  | b0 :: b1 :: b2 :: b3 :: b4 :: b5 :: b6 :: b7 :: rest =>
      let high := readBE32Bytes b0 b1 b2 b3
      let low := readBE32Bytes b4 b5 b6 b7
      some (high * 4294967296 + low, rest)
  | _ => none

def readBytes (bytes : List UInt8) : Option (List UInt8 × List UInt8) := do
  let (count, rest) ← readBE32 bytes
  if rest.length < count then
    none
  else
    some (rest.take count, rest.drop count)

mutual
  partial def parseValue (bytes : List UInt8) : Option (QValue × List UInt8) := do
    let kind :: rest := bytes | none
    match kind.toNat with
    | 0 =>
      let (text, tail) ← readBytes rest
      some (.string text, tail)
    | 1 =>
      let (bits, tail) ← readBE32 rest
      some (.int bits, tail)
    | 2 =>
      let (bits, tail) ← readBE64 rest
      some (.long bits, tail)
    | 3 =>
      let (bits, tail) ← readBE32 rest
      some (.float bits, tail)
    | 4 =>
      let (bits, tail) ← readBE64 rest
      some (.double bits, tail)
    | 5 =>
      let value :: tail := rest | none
      some (.boolean (value != 0), tail)
    | 6 => some (.null, rest)
    | 7 =>
      let tag :: afterTag := rest | none
      let (bits, tail) ← readBE32 afterTag
      some (.integral bits tag, tail)
    | 8 =>
      let (name, tail) ← readBytes rest
      some (.classType name, tail)
    | 9 =>
      let (owner, afterOwner) ← readBytes rest
      let (entry, tail) ← readBytes afterOwner
      some (.enumEntry owner entry, tail)
    | 10 => do
      let (count, afterCount) ← readBE32 rest
      let (elements, tail) ← parseValues count afterCount []
      some (.array elements, tail)
    | 11 => do
      let (descriptor, elements, tail) ← parseAnnotation rest
      some (.annotation descriptor elements, tail)
    | _ => none

  partial def parseValues (count : Nat) (bytes : List UInt8) (acc : List QValue) : Option (List QValue × List UInt8) :=
    match count with
    | 0 => some (acc.reverse, bytes)
    | count + 1 => do
      let (value, rest) ← parseValue bytes
      parseValues count rest (value :: acc)

  partial def parseElements (count : Nat) (bytes : List UInt8) (acc : List QElement) : Option (List QElement × List UInt8) :=
    match count with
    | 0 => some (acc.reverse, bytes)
    | count + 1 => do
      let (name, afterName) ← readBytes bytes
      let (value, rest) ← parseValue afterName
      parseElements count rest (.mk name value :: acc)

  partial def parseAnnotation (bytes : List UInt8) : Option (List UInt8 × List QElement × List UInt8) := do
    let (descriptor, afterDescriptor) ← readBytes bytes
    let (count, afterCount) ← readBE32 afterDescriptor
    let (elements, tail) ← parseElements count afterCount []
    some (descriptor, elements, tail)
end

def byteListLess : List UInt8 → List UInt8 → Bool
  | [], [] => false
  | [], _ :: _ => true
  | _ :: _, [] => false
  | x :: xs, y :: ys =>
    if x == y then byteListLess xs ys else x < y

def insertElement (element : QElement) : List QElement → List QElement
  | [] => [element]
  | x :: rest =>
    if byteListLess (elementName element) (elementName x) then
      element :: x :: rest
    else
      x :: insertElement element rest

def sortElements : List QElement → List QElement
  | [] => []
  | x :: rest => insertElement x (sortElements rest)

def replaceOrAppendElement (element : QElement) : List QElement → List QElement
  | [] => [element]
  | x :: rest =>
    if elementName x == elementName element then
      element :: rest
    else
      x :: replaceOrAppendElement element rest

def mergeElements : List QElement → List QElement → List QElement
  | [], acc => acc
  | x :: rest, acc => mergeElements rest (replaceOrAppendElement x acc)

def intercalateComma : List (List UInt8) → List UInt8
  | [] => []
  | [x] => x
  | x :: y :: rest => x ++ commaByte :: intercalateComma (y :: rest)

mutual
  partial def encodeArrayValues : List QValue → List (List UInt8)
    | [] => []
    | x :: rest => encodeValue x :: encodeArrayValues rest

  partial def encodeValue : QValue → List UInt8
    | .string text => ascii 0x73 ++ decimalDigits text.length ++ ascii 0x3A ++ text
    | .int bits => ascii 0x49 ++ signedDecimal 32 bits
    | .long bits => ascii 0x4A ++ signedDecimal 64 bits
    | .float bits => ascii 0x46 ++ decimalDigits bits
    | .double bits => ascii 0x44 ++ decimalDigits bits
    | .boolean true => [0x5A, 0x31]
    | .boolean false => [0x5A, 0x30]
    | .null => [0x4E]
    | .integral bits tag => decimalDigits tag.toNat ++ ascii 0x3A ++ signedDecimal 32 bits
    | .classType name => name
    | .enumEntry owner entry => owner ++ ascii 0x2E ++ entry
    | .array elements => ascii 0x5B ++ intercalateComma (encodeArrayValues elements) ++ ascii 0x5D
    | .annotation descriptor elements => encodeAnnotation descriptor elements

  partial def encodeElements : List QElement → List (List UInt8)
    | [] => []
    | .mk name value :: rest => (name ++ ascii equalsByte ++ encodeValue value) :: encodeElements rest

  partial def encodeAnnotation (descriptor : List UInt8) (elements : List QElement) : List UInt8 :=
    descriptor ++ intercalateComma (encodeElements (sortElements (mergeElements elements [])))
end

private def utf8Bytes (text : String) : List UInt8 := text.toUTF8.toList

/-- Canonicalize a serialized qualifier annotation. Input elements are already
    in default-then-explicit order; replacement of a duplicate key here is what
    makes an explicit value override the default before deterministic sorting. -/
def canonicalQualifierKey (bytes : List UInt8) : Option (List UInt8) := do
  let (descriptor, elements, tail) ← parseAnnotation bytes
  if tail.isEmpty then
    some (encodeAnnotation descriptor elements)
  else
    none

theorem explicit_override_and_name_order_instance :
    canonicalQualifierKey (
      [0,0,0,2] ++ utf8Bytes "LQ" ++
      [0,0,0,3] ++
      [0,0,0,1] ++ utf8Bytes "z" ++ [1,0,0,0,1] ++
      [0,0,0,1] ++ utf8Bytes "a" ++ [1,0,0,0,2] ++
      [0,0,0,1] ++ utf8Bytes "z" ++ [1,0,0,0,3]
    ) = some (utf8Bytes "LQ" ++ utf8Bytes "a=I2,z=I3") := by
  native_decide

end ParserProofs.MetroQualifierKey
