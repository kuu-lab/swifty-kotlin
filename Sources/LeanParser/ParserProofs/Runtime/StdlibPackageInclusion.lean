/-
Record-shaped stdlib package inclusion for the generated scan binding.
Input is `[profile, exactCount, exacts..., prefixCount, prefixes..., packageCount, packages...]`
with length-prefixed byte strings; the trailing array reproduces the original
`[decisionCount, include0, ...]` encoding. Malformed input reports valid = 0.
-/
import ParserProofs.StdlibPackageInclusion

namespace ParserProofs.Runtime.StdlibPackageInclusion

open ParserProofs.StdlibPackageInclusion

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

private def parseStringBytes (words : List UInt64) (wordCount : Nat) :
    Option (SPBytes × List UInt64 × Nat) :=
  match words with
  | [] => none
  | countWord :: rest =>
    let count := countWord.toNat
    let restCount := wordCount - 1
    if restCount < count then
      none
    else
      let bytes := (rest.take count).map fun word => UInt8.ofNat (word.toNat % 256)
      some (bytes, rest.drop count, restCount - count)

private def parseStrings : Nat → List UInt64 → Nat → Option (List SPBytes × List UInt64 × Nat)
  | 0, rest, wordCount => some ([], rest, wordCount)
  | count + 1, words, wordCount =>
    match parseStringBytes words wordCount with
    | none => none
    | some (bytes, rest, restCount) =>
      match parseStrings count rest restCount with
      | none => none
      | some (strings, remaining, remainingCount) => some (bytes :: strings, remaining, remainingCount)

private def parseCountedInput (words : List UInt64) : Option SPInput :=
  match words with
  | [] => none
  | profileWord :: exactCountWord :: rest =>
    match parseStrings exactCountWord.toNat rest (words.length - 2) with
    | none => none
    | some (exact, afterExact, exactCount) =>
      match afterExact with
      | [] => none
      | prefixCountWord :: afterPrefixCount =>
        match parseStrings prefixCountWord.toNat afterPrefixCount (exactCount - 1) with
        | none => none
        | some (prefixes, afterPrefixes, prefixCount) =>
          match afterPrefixes with
          | [] => none
          | packageCountWord :: afterPackageCount =>
            match parseStrings packageCountWord.toNat afterPackageCount (prefixCount - 1) with
            | none => none
            | some (packages, _, remainingCount) =>
              if remainingCount == 0 then
                some {
                  profile := profileWord.toNat,
                  exactExcluded := exact,
                  prefixExcluded := prefixes,
                  packages := packages
                }
              else
                none
  | _ => none

-- @describe word
def run (input : Input) : Result :=
  match parseCountedInput input.words.toList with
  | none => ⟨0, #[]⟩
  | some spInput =>
    let decisions := spDecisions spInput
    ⟨1, ((UInt64.ofNat decisions.length :: decisions.map fun decision => if decision then 1 else 0) : List UInt64).toArray⟩

end ParserProofs.Runtime.StdlibPackageInclusion
