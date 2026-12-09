/-
Record-shaped macOS linker force-load planning for the generated scan binding.
Input is the counted length-prefixed argument byte strings; the output
trailing array reproduces the original plan encoding exactly. Malformed input
reports valid = 0 in the fixed output.
-/
import ParserProofs.LinkerForceLoadPlan

namespace ParserProofs.Runtime.LinkerForceLoadPlan

open ParserProofs.LinkerForceLoadPlan

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

private def lfEncodeArgument (bytes : LFArgument) : List UInt64 :=
  UInt64.ofNat bytes.length :: bytes.map fun byte => UInt64.ofNat byte.toNat

private def lfEncodeArguments (arguments : List LFArgument) : List UInt64 :=
  arguments.flatMap lfEncodeArgument

private def lfEncodePlan (plan : LFPlan) : List UInt64 :=
  [(if plan.valid then 1 else 0 : UInt64),
   UInt64.ofNat plan.forceLoadedPaths.length,
   UInt64.ofNat plan.keptArguments.length] ++
  lfEncodeArguments plan.forceLoadedPaths ++
  lfEncodeArguments plan.keptArguments

private def lfBytesAreValid (words : List UInt64) : Bool :=
  words.all fun word => word.toNat <= 255

private def lfParseArguments : Nat → List UInt64 → Nat → List LFArgument → Option (List LFArgument)
  | 0, words, _, reversed =>
    if words.isEmpty then some reversed.reverse else none
  | count + 1, lengthWord :: rest, wordCount, reversed =>
    let byteCount := lengthWord.toNat
    let restCount := wordCount - 1
    if restCount < byteCount then
      none
    else
      let byteWords := rest.take byteCount
      if lfBytesAreValid byteWords then
        let bytes := byteWords.map fun word => word.toUInt8
        lfParseArguments count (rest.drop byteCount) (restCount - byteCount) (bytes :: reversed)
      else
        none
  | _ + 1, [], _, _ => none

private def lfParseInput (words : List UInt64) : Option (List LFArgument) :=
  match words with
  | [] => none
  | countWord :: rest => lfParseArguments countWord.toNat rest rest.length []

-- @describe word
def run (input : Input) : Result :=
  match lfParseInput input.words.toList with
  | none => ⟨0, #[]⟩
  | some arguments =>
    ⟨1, (lfEncodePlan (lfPlan arguments)).toArray⟩

end ParserProofs.Runtime.LinkerForceLoadPlan
