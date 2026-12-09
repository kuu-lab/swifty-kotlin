/-
Record-shaped linker argument-shape validation for the generated scan binding.
Input is `[fromDriver, executableInitial]`, then the shared length-prefixed
encoding for the path component, output marker, argument initials, and arguments.
-/
import ParserProofs.LinkerArgumentShape
import ParserProofs.LinkerForceLoadPlan

namespace ParserProofs.Runtime.LinkerArgumentShape

open ParserProofs.LinkerForceLoadPlan

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  accepted : UInt64

private def bytesAreValid (words : List UInt64) : Bool :=
  words.all fun word => word.toNat <= 255

private def parseArguments : Nat → List UInt64 → Nat → List LFArgument → Option (List LFArgument)
  | 0, words, _, reversed =>
    if words.isEmpty then some reversed.reverse else none
  | count + 1, lengthWord :: rest, wordCount, reversed =>
    let byteCount := lengthWord.toNat
    let restCount := wordCount - 1
    if restCount < byteCount then
      none
    else
      let byteWords := rest.take byteCount
      if bytesAreValid byteWords then
        let bytes := byteWords.map fun word => word.toUInt8
        parseArguments count (rest.drop byteCount) (restCount - byteCount) (bytes :: reversed)
      else
        none
  | _ + 1, [], _, _ => none

private def parseInput (words : List UInt64) : Option (List LFArgument) :=
  match words with
  | [] => none
  | countWord :: rest => parseArguments countWord.toNat rest rest.length []

-- @describe word
def run (input : Input) : Result :=
  let words := input.words.toList
  match words with
  | fromDriver :: executableInitial :: rest =>
    match parseInput rest with
    | some (pathComponent :: marker :: argumentInitials :: arguments) =>
      if fromDriver > 1 || executableInitial > 127 || argumentInitials.length != arguments.length then
        ⟨0, 0⟩
      else
        let accepted := ParserProofs.LinkerArgumentShape.accepts executableInitial.toUInt8 pathComponent marker
          argumentInitials (fromDriver == 1) arguments
        ⟨1, if accepted then 1 else 0⟩
    | _ => ⟨0, 0⟩
  | _ => ⟨0, 0⟩

end ParserProofs.Runtime.LinkerArgumentShape
