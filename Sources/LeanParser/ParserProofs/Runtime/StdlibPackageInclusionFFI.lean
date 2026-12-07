import ParserProofs.StdlibPackageInclusion

/-!
FFI wrapper for minimal-profile stdlib package inclusion.

Input starts with `[profile, exactCount, exact strings..., prefixCount, prefix strings...]`,
where every string is `[byteCount, byte0, ...]`. The remaining words are either:
* `[0, packageCount, package strings...]`, returning `[decisionCount, include0, include1, ...]`.
* `[1, source words...]`, returning `[include, package bytes...]`. Source words
  carry UTF-8 bytes in bits 0–7 and mark ASCII bytes continuing into a
  multi-scalar character in bit 8.
-/
namespace ParserProofs.Runtime.StdlibPackageInclusionFFI

open ParserProofs.StdlibPackageInclusion

@[extern "kswiftk_lean_stdlib_package_inclusion_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_stdlib_package_inclusion_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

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

@[export kswiftk_lean_stdlib_package_inclusion_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let mut words : Array UInt64 := #[]
  for i in [0:inputCount.toNat] do
    words := words.push (readWord context (UInt64.ofNat i))
  match parseConfig words.toList with
  | some (input, 0 :: packageCount :: payload) =>
    match parseStrings packageCount.toNat payload payload.length with
    | some (packages, [], 0) =>
      let decisions := spDecisions { input with packages }
      writeWord context (UInt64.ofNat decisions.length)
      for decision in decisions do
        writeWord context (if decision then 1 else 0)
      return UInt64.ofNat (decisions.length + 1)
    | _ => return failure
  | some (input, 1 :: source) =>
    let package := spDeclaredPackage source
    writeWord context (if spIncludes input package then 1 else 0)
    for byte in package do
      writeWord context (UInt64.ofNat byte.toNat)
    return UInt64.ofNat (package.length + 1)
  | _ => return failure

end ParserProofs.Runtime.StdlibPackageInclusionFFI
