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

private def parseStringBytes (words : List UInt64) : Option (SPBytes × List UInt64) :=
  match words with
  | [] => none
  | countWord :: rest =>
    let count := countWord.toNat
    if rest.length < count then
      none
    else
      let bytes := (rest.take count).map fun word => UInt8.ofNat (word.toNat % 256)
      some (bytes, rest.drop count)

private def parseStrings : Nat → List UInt64 → Option (List SPBytes × List UInt64)
  | 0, rest => some ([], rest)
  | count + 1, words =>
    match parseStringBytes words with
    | none => none
    | some (bytes, rest) =>
      match parseStrings count rest with
      | none => none
      | some (strings, remaining) => some (bytes :: strings, remaining)

private def parseCountedInput (words : List UInt64) : Option SPInput :=
  match words with
  | [] => none
  | profileWord :: exactCountWord :: rest =>
    match parseStrings exactCountWord.toNat rest with
    | none => none
    | some (exact, afterExact) =>
      match afterExact with
      | [] => none
      | prefixCountWord :: afterPrefixCount =>
        match parseStrings prefixCountWord.toNat afterPrefixCount with
        | none => none
        | some (prefixes, afterPrefixes) =>
          match afterPrefixes with
          | [] => none
          | packageCountWord :: afterPackageCount =>
            match parseStrings packageCountWord.toNat afterPackageCount with
            | none => none
            | some (packages, remaining) =>
              if remaining.isEmpty then
                some {
                  profile := profileWord.toNat,
                  exactExcluded := exact,
                  prefixExcluded := prefixes,
                  packages := packages
                }
              else
                none
  | _ => none

def run (input : Input) : Result :=
  match parseCountedInput input.words.toList with
  | none => ⟨0, #[]⟩
  | some spInput =>
    let decisions := spDecisions spInput
    ⟨1, ((UInt64.ofNat decisions.length :: decisions.map fun decision => if decision then 1 else 0) : List UInt64).toArray⟩

end ParserProofs.Runtime.StdlibPackageInclusion
