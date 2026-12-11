/-
Record-shaped stdlib package inclusion for the generated scan binding.
Input starts with `[profile, exactCount, exacts..., prefixCount, prefixes...]`,
where every string is length-prefixed bytes. The remaining words are either
`[0, packageCount, packages...]` or `[1, source words...]`; the trailing array
reproduces the original decision or `[include, package bytes...]` encoding.
Malformed input reports valid = 0.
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

private def parseStringsRev : Nat → List UInt64 → Nat → List SPBytes →
    Option (List SPBytes × List UInt64 × Nat)
  | 0, rest, wordCount, acc => some (acc.reverse, rest, wordCount)
  | count + 1, words, wordCount, acc =>
    match parseStringBytes words wordCount with
    | none => none
    | some (bytes, rest, restCount) =>
      parseStringsRev count rest restCount (bytes :: acc)

private def parseStrings (count : Nat) (words : List UInt64) (wordCount : Nat) :
    Option (List SPBytes × List UInt64 × Nat) :=
  parseStringsRev count words wordCount []

private def parseConfig (words : List UInt64) : Option (SPInput × List UInt64) :=
  match words with
  | profileWord :: exactCountWord :: rest =>
    match parseStrings exactCountWord.toNat rest (words.length - 2) with
    | none => none
    | some (exact, afterExact, exactRemaining) =>
      match afterExact with
      | [] => none
      | prefixCountWord :: afterPrefixCount =>
        match parseStrings prefixCountWord.toNat afterPrefixCount (exactRemaining - 1) with
        | none => none
        | some (prefixes, payload, _) =>
          some ({
            profile := profileWord.toNat,
            exactExcluded := exact,
            prefixExcluded := prefixes,
            packages := []
          }, payload)
  | _ => none

-- @describe word
def run (input : Input) : Result :=
  match parseConfig input.words.toList with
  | some (baseInput, 0 :: packageCountWord :: payload) =>
    match parseStrings packageCountWord.toNat payload payload.length with
    | some (packages, [], 0) =>
      let decisions := spDecisions { baseInput with packages }
      ⟨1, ((UInt64.ofNat decisions.length :: decisions.map fun decision => if decision then 1 else 0) : List UInt64).toArray⟩
    | _ => ⟨0, #[]⟩
  | some (baseInput, 1 :: source) =>
    let package := spDeclaredPackage source
    let includeWord : UInt64 := if spIncludes baseInput package then 1 else 0
    ⟨1, (includeWord :: package.map fun byte => UInt64.ofNat byte.toNat).toArray⟩
  | _ => ⟨0, #[]⟩

end ParserProofs.Runtime.StdlibPackageInclusion
