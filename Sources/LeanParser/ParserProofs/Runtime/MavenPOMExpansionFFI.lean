import ParserProofs.MavenPOMExpansion

/-!
Word-plan FFI for bounded Maven POM property expansion.
Input layout: `[textByteCount, propertyCount, text bytes...]`, followed by
entries of `[keyByteCount, valueByteCount, key bytes..., value bytes...]`.
All byte strings use one UTF-8 byte per word. Output is `[byteCount, bytes...]`.
-/

namespace ParserProofs.Runtime.MavenPOMExpansionFFI

open ParserProofs.MavenPOMExpansion

@[extern "kswiftk_lean_word_plan_read_input"]
opaque mpReadInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque mpWriteOutput (context : USize) (index value : UInt64) : IO Unit

def mpEncodeOutput (bytes : MPBytes) : List UInt64 :=
  UInt64.ofNat bytes.length :: bytes.map fun byte => UInt64.ofNat byte.toNat

def mpTakeBytes : Nat → List UInt64 → Option (MPBytes × List UInt64)
  | 0, words => some ([], words)
  | count + 1, word :: rest =>
    if word.toNat <= 255 then
      match mpTakeBytes count rest with
      | some (bytes, tail) => some ((word.toUInt8 :: bytes), tail)
      | none => none
    else
      none
  | _ + 1, [] => none

def mpParseEntries : Nat → List UInt64 → List MPProperty → Option (List MPProperty)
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

def mpParseInput (words : List UInt64) : Option (MPBytes × List MPProperty) :=
  match words with
  | textCountWord :: propertyCountWord :: rest =>
    match mpTakeBytes textCountWord.toNat rest with
    | none => none
    | some (text, entries) =>
      match mpParseEntries propertyCountWord.toNat entries [] with
      | none => none
      | some properties => some (text, properties)
  | _ => none

def mpReadAll (context : USize) (count : Nat) : IO (List UInt64) := do
  let mut words : Array UInt64 := #[]
  for index in [0:count] do
    words := words.push (mpReadInput context index.toUInt64)
  return words.toList

def mpWriteWords (context : USize) : List UInt64 → Nat → IO Unit
  | [], _ => pure ()
  | word :: rest, index => do
    mpWriteOutput context index.toUInt64 word
    mpWriteWords context rest (index + 1)

@[export kswiftk_lean_maven_pom_expansion_compute]
def mpCompute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let input ← mpReadAll context inputCount.toNat
  match mpParseInput input with
  | none => return failure
  | some (text, properties) =>
    let encoded := mpEncodeOutput (mpExpand text properties)
    mpWriteWords context encoded 0
    return UInt64.ofNat encoded.length

end ParserProofs.Runtime.MavenPOMExpansionFFI
