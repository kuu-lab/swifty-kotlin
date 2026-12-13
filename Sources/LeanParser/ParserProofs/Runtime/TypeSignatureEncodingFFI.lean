import ParserProofs.TypeSignatureEncoding
import ParserProofs.Runtime.LeanBatch

set_option warningAsError true

namespace ParserProofs.Runtime.TypeSignatureEncodingFFI

open ParserProofs.TypeSignatureEncoding

private abbrev Decoder := StateT USize IO

private def invalid {α : Type} : IO α := throw (IO.userError "Invalid type signature input")

private def word (context : USize) : Decoder UInt64 := do
  let index ← get
  let value ← LeanBatch.read context index
  set (index + 1)
  return value

private def bit (context : USize) : Decoder Bool := do
  match ← word context with
  | 0 => return false
  | 1 => return true
  | _ => invalid

private def nullability (context : USize) : Decoder Nullability := do
  match nullabilityOfTag (← word context) with
  | some value => return value
  | none => invalid

private def symbol (context : USize) : Decoder Int := do
  let raw ← word context
  if raw > 0xFFFFFFFF then invalid else return raw.toUInt32.toInt32.toInt

private def text (context : USize) : Decoder String := do
  let count := (← word context).toNat
  let mut bytes := ByteArray.empty
  for _ in [:count] do
    let byte ← word context
    if byte > 255 then return ← invalid
    bytes := bytes.push byte.toUInt8
  match String.fromUTF8? bytes with
  | some result => return result
  | none => invalid

private def takeTypes (count : Nat) (stack : List String) : IO (List String × List String) := do
  let mut rest := stack
  let mut types := []
  for _ in [:count] do
    match rest with
    | [] => return ← invalid
    | head :: tail =>
      types := head :: types
      rest := tail
  return (types, rest)

private def takeType : List String → IO (String × List String)
  | head :: tail => pure (head, tail)
  | [] => invalid

-- The first word selects platform nullability preservation. Postorder operations then carry
-- a tag, nullability, and a tag-specific payload. Counts refer to the immediately preceding
-- children in source order. Text is a byte count followed by UTF-8 bytes.
private def operation (context : USize) (tag : UInt64) (stack : List String) :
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

private def decode (context inputCount : USize) : Decoder String := do
  let preservePlatform ← bit context
  let mut stack := []
  while (← get) < inputCount do
    let tag ← word context
    let marker ← nullability context
    let (encoded, rest) ← operation context tag stack
    stack := applyNullability preservePlatform marker encoded :: rest
  match stack with
  | [signature] => return signature
  | _ => invalid

@[export kswiftk_lean_type_signature_encoding_compute]
def compute (context inputCount : USize) : IO Unit := do
  let (signature, _) ← (decode context inputCount).run 0
  for byte in signature.toUTF8 do
    LeanBatch.append context byte.toUInt64

@[export kswiftk_lean_type_signature_value_class_policy]
def valueClassPolicy (nullabilityTag : UInt8) (unbox preservePlatform : Bool) : UInt8 :=
  match nullabilityOfTag nullabilityTag.toUInt64 with
  | some marker => if usesUnderlyingType marker unbox preservePlatform then 1 else 0
  | none => 2

end ParserProofs.Runtime.TypeSignatureEncodingFFI
