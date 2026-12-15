import ParserProofs.DeclarationCacheKey
import ParserProofs.IncrementalCache

namespace ParserProofs.Runtime.DeclarationCacheKey

open ParserProofs.DeclarationCacheKey

structure Input where
  bytes : ByteArray

structure Result where
  words : Array UInt64

/-- Four UTF-8 frames followed by name/signature pairs. A signature frame
    carries a presence byte so an empty signature is distinct from absence. -/
def decode (bytes : ByteArray) : Option ByteArray := do
  let environment :: id :: signature :: body :: rest ← CLIArguments.parseInput bytes.toList | none
  let fields := rest.toArray
  guard (fields.size % 2 == 0)
  let mut deps := #[]
  for i in [:fields.size:2] do
    let name ← String.fromUTF8? ⟨(← fields[i]?).toArray⟩
    let hash ← match ← fields[i + 1]? with
      | [0] => some none
      | 1 :: raw => some (some (ByteArray.mk raw.toArray))
      | _ => none
    deps := deps.push (⟨name, hash⟩ : Dependency)
  return material ⟨environment.toArray⟩ ⟨id.toArray⟩ ⟨signature.toArray⟩ ⟨body.toArray⟩ deps

-- @describe word ParserProofs.Runtime.DeclarationCacheKey.run
def run (input : Input) : Result :=
  match decode input.bytes with
  | none => ⟨#[]⟩
  | some bytes => ⟨bytes.data.map UInt8.toUInt64⟩

end ParserProofs.Runtime.DeclarationCacheKey
