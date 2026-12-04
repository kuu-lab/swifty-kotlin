import ParserProofs.StdlibPackageInclusion

/-!
FFI wrapper for minimal-profile stdlib package inclusion.

The input starts with `[profile, exactCount, exact strings..., prefixCount, prefix strings...]`,
where each string is `[byteCount, byte0, ...]`. The remaining words are either:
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

private def parseStringBytes (words : List UInt64) : Option (SPBytes × List UInt64) :=
  match words with
  | [] => none
  | countWord :: rest =>
    let count := countWord.toNat
    let (stringWords, remaining) := rest.splitAt count
    if stringWords.length != count then
      none
    else
      let bytes := stringWords.map fun word => UInt8.ofNat word.toNat
      some (bytes, remaining)

private def parseStrings : Nat → List UInt64 → Option (List SPBytes × List UInt64)
  | 0, rest => some ([], rest)
  | count + 1, words =>
    match parseStringBytes words with
    | none => none
    | some (bytes, rest) =>
      match parseStrings count rest with
      | none => none
      | some (strings, remaining) => some (bytes :: strings, remaining)

private def parseConfig (words : List UInt64) : Option (SPInput × List UInt64) := do
  let profile :: exactCount :: rest := words | none
  let (exact, prefixCount :: afterPrefixCount) ← parseStrings exactCount.toNat rest
    | none
  let (prefixes, payload) ← parseStrings prefixCount.toNat afterPrefixCount
  return (⟨profile.toNat, exact, prefixes, []⟩, payload)

@[export kswiftk_lean_stdlib_package_inclusion_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let mut words : Array UInt64 := #[]
  for i in [0:inputCount.toNat] do
    words := words.push (readWord context (UInt64.ofNat i))
  match parseConfig words.toList with
  | some (input, 0 :: packageCount :: payload) =>
    let some (packages, []) := parseStrings packageCount.toNat payload
      | return failure
    let decisions := spDecisions { input with packages }
    writeWord context (UInt64.ofNat decisions.length)
    for decision in decisions do
      writeWord context (if decision then 1 else 0)
    return UInt64.ofNat (decisions.length + 1)
  | some (input, 1 :: source) =>
    let package := spDeclaredPackage source
    writeWord context (if spIncludes input package then 1 else 0)
    for byte in package do
      writeWord context (UInt64.ofNat byte.toNat)
    return UInt64.ofNat (package.length + 1)
  | _ => return failure

end ParserProofs.Runtime.StdlibPackageInclusionFFI
