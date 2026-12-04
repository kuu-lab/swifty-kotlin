import ParserProofs.StdlibPackageInclusion

/-!
FFI wrapper for minimal-profile stdlib package inclusion.

Input words:
`[profile, exactCount, exact strings..., prefixCount, prefix strings..., packageCount, package strings...]`
where every string is `[byteCount, byte0, ...]`.
Output words: `[decisionCount, include0, include1, ...]`.
-/
namespace ParserProofs.Runtime.StdlibPackageInclusionFFI

open ParserProofs.StdlibPackageInclusion

@[extern "kswiftk_lean_stdlib_package_inclusion_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_stdlib_package_inclusion_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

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

@[export kswiftk_lean_stdlib_package_inclusion_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let mut words : Array UInt64 := #[]
  for i in [0:inputCount.toNat] do
    words := words.push (readWord context (UInt64.ofNat i))
  match parseCountedInput words.toList with
  | none => return failure
  | some input =>
    let decisions := spDecisions input
    writeWord context (UInt64.ofNat decisions.length)
    for decision in decisions do
      writeWord context (if decision then 1 else 0)
    return UInt64.ofNat (decisions.length + 1)

end ParserProofs.Runtime.StdlibPackageInclusionFFI
