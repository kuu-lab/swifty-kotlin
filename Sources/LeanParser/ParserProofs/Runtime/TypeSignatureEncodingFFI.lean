import ParserProofs.TypeSignatureEncoding

set_option warningAsError true

namespace ParserProofs.Runtime.TypeSignatureEncodingFFI

open ParserProofs.TypeSignatureEncoding

private abbrev Decoder := StateT Nat Option

private def invalid {α : Type} : Option α := none

private def word (context : Array UInt64) : Decoder UInt64 := do
  let index ← get
  let value ← context[index]?
  set (index + 1)
  return value

private def bit (context : Array UInt64) : Decoder Bool := do
  match ← word context with
  | 0 => return false
  | 1 => return true
  | _ => invalid

private def nullability (context : Array UInt64) : Decoder Nullability := do
  match nullabilityOfTag (← word context) with
  | some value => return value
  | none => invalid

private def symbol (context : Array UInt64) : Decoder Int := do
  let raw ← word context
  if raw > 0xFFFFFFFF then invalid else return raw.toUInt32.toInt32.toInt

private def text (context : Array UInt64) : Decoder String := do
  let count := (← word context).toNat
  let mut bytes := ByteArray.empty
  for _ in [:count] do
    let byte ← word context
    if byte > 255 then return ← invalid
    bytes := bytes.push byte.toUInt8
  match String.fromUTF8? bytes with
  | some result => return result
  | none => invalid

private def takeTypes (count : Nat) (stack : List String) : Option (List String × List String) := do
  let mut rest := stack
  let mut types := []
  for _ in [:count] do
    match rest with
    | [] => return ← invalid
    | head :: tail =>
      types := head :: types
      rest := tail
  return (types, rest)

private def takeType : List String → Option (String × List String)
  | head :: tail => pure (head, tail)
  | [] => invalid

-- The first word selects platform nullability preservation. Postorder operations then carry
-- a tag, nullability, and a tag-specific payload. Counts refer to the immediately preceding
-- children in source order. Text is a byte count followed by UTF-8 bytes.
private def operation (context : Array UInt64) (tag : UInt64) (stack : List String) :
    Decoder (String × List String) := do
  match tag with
  | 0 => return ("E", stack)
  | 1 => return ("U", stack)
  | 2 => return ("N", stack)
  | 3 => return ("A", stack)
  | 4 => return ("Lkotlin_String;", stack)
  | 5 =>
    match primitive (← word context) with
    | some code => return (code, stack)
    | none => invalid
  | 6 | 7 =>
    let (arguments, rest) ← takeTypes (← word context).toNat stack
    let name ← if tag == 6 then
      let count := (← word context).toNat
      let mut components := []
      for _ in [:count] do components := (← text context) :: components
      pure (namedClass components.reverse)
    else
      pure (missingClass (← symbol context))
    return (classType name arguments, rest)
  | 8 =>
    let (underlying, rest) ← takeType stack
    return (valueClass underlying, rest)
  | 9 => return (typeParameter (← symbol context), stack)
  | 10 =>
    let contexts := (← word context).toNat
    let hasReceiver ← bit context
    let parameters := (← word context).toNat
    let isSuspend ← bit context
    let isCallableReference ← bit context
    let (result, stack) ← takeType stack
    let (parameters, stack) ← takeTypes parameters stack
    let (receiver, stack) ← if hasReceiver then do
      let (receiver, rest) ← takeType stack
      pure (some receiver, rest)
    else pure (none, stack)
    let (contexts, rest) ← takeTypes contexts stack
    return (functionType contexts receiver parameters result isSuspend isCallableReference, rest)
  | 11 =>
    let (argument, rest) ← takeType stack
    return (kClass argument, rest)
  | 12 =>
    let (parts, rest) ← takeTypes (← word context).toNat stack
    return (intersection parts, rest)
  | 13 | 14 =>
    let (argument, rest) ← takeType stack
    return ((if tag == 13 then covariant else contravariant) argument, rest)
  | 15 => return ("*", stack)
  | _ => invalid

private def decode (context : Array UInt64) : Decoder String := do
  let preservePlatform ← bit context
  let mut stack := []
  for _ in [:context.size] do
    if (← get) >= context.size then break
    let tag ← word context
    let marker ← nullability context
    let (encoded, rest) ← operation context tag stack
    stack := applyNullability preservePlatform marker encoded :: rest
  match stack with
  | [signature] => return signature
  | _ => invalid

end ParserProofs.Runtime.TypeSignatureEncodingFFI

namespace ParserProofs.Runtime.TypeSignatureEncode

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  byteCount : UInt64
  packedBytes : Array UInt64

-- @describe word ParserProofs.Runtime.TypeSignatureEncode.run
def run (input : Input) : Result := Id.run do
  let some (signature, _) := (ParserProofs.Runtime.TypeSignatureEncodingFFI.decode input.words).run 0
    | return ⟨false, 0, #[]⟩
  let bytes := signature.toUTF8
  let mut words := #[]
  let mut word : UInt64 := 0
  for i in [:bytes.size] do
    word := word ||| (bytes[i]!.toUInt64 <<< UInt64.ofNat (8 * (i % 8)))
    if i % 8 == 7 then
      words := words.push word
      word := 0
  if bytes.size % 8 != 0 then
    words := words.push word
  return ⟨true, bytes.size.toUInt64, words⟩

end ParserProofs.Runtime.TypeSignatureEncode

namespace ParserProofs.Runtime.TypeSignaturePolicy

open ParserProofs.TypeSignatureEncoding

structure Input where
  nullabilityTag : UInt8
  unbox : Bool
  preservePlatform : Bool

structure Result where
  valid : Bool
  useUnderlying : Bool

-- @describe scalar ParserProofs.Runtime.TypeSignaturePolicy.run
def run (input : Input) : Result :=
  match nullabilityOfTag input.nullabilityTag.toUInt64 with
  | some marker => ⟨true, usesUnderlyingType marker input.unbox input.preservePlatform⟩
  | none => ⟨false, false⟩

end ParserProofs.Runtime.TypeSignaturePolicy
