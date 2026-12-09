/-
Record-shaped Maven POM property expansion for the generated scan binding.
Input is `[textCount, propertyCount, text bytes..., (keyCount, valueCount,
key bytes..., value bytes...)...]`; the trailing array reproduces the original
length-prefixed expanded-byte encoding. Malformed input reports valid = 0.
-/
import ParserProofs.MavenPOMExpansion

namespace ParserProofs.Runtime.MavenPOMExpansion

open ParserProofs.MavenPOMExpansion

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

private def mpEncodeOutput (bytes : MPBytes) : List UInt64 :=
  UInt64.ofNat bytes.length :: bytes.map fun byte => UInt64.ofNat byte.toNat

private def mpTakeBytes : Nat → List UInt64 → Option (MPBytes × List UInt64)
  | 0, words => some ([], words)
  | count + 1, word :: rest =>
    if word.toNat <= 255 then
      match mpTakeBytes count rest with
      | some (bytes, tail) => some ((word.toUInt8 :: bytes), tail)
      | none => none
    else
      none
  | _ + 1, [] => none

private def mpParseEntries : Nat → List UInt64 → List MPProperty → Option (List MPProperty)
  | 0, words, reversed =>
    if words.isEmpty then some reversed.reverse else none
  | count + 1, keyCountWord :: valueCountWord :: rest, reversed =>
    match mpTakeBytes keyCountWord.toNat rest with
    | none => none
    | some (key, afterKey) =>
      match mpTakeBytes valueCountWord.toNat afterKey with
      | none => none
      | some (value, tail) =>
        mpParseEntries count tail ((key, value) :: reversed)
  | _ + 1, _, _ => none

private def mpParseInput (words : List UInt64) : Option (MPBytes × List MPProperty) :=
  match words with
  | textCountWord :: propertyCountWord :: rest =>
    match mpTakeBytes textCountWord.toNat rest with
    | none => none
    | some (text, entries) =>
      match mpParseEntries propertyCountWord.toNat entries [] with
      | none => none
      | some properties => some (text, properties)
  | _ => none

-- @describe word
def run (input : Input) : Result :=
  match mpParseInput input.words.toList with
  | none => ⟨0, #[]⟩
  | some (text, properties) =>
    ⟨1, (mpEncodeOutput (mpExpand text properties)).toArray⟩

end ParserProofs.Runtime.MavenPOMExpansion
