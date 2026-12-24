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

namespace ParserProofs.Runtime.IncrementalFileChanges

structure ScanInput where
  rows : Array UInt64

structure ScanResult where
  positions : Array UInt64

def hasChanged (requested : Bool) (current previous : UInt64) : Bool :=
  if requested then current == 0 || previous == 0 || current != previous
  else previous != 0

-- @describe word ParserProofs.Runtime.IncrementalFileChanges.run
def run (input : ScanInput) : ScanResult := Id.run do
  let mut positions := #[]
  for row in [:input.rows.size / 3] do
    let offset := row * 3
    let requested := input.rows.getD offset 0 == 1
    let current := input.rows.getD (offset + 1) 0
    let previous := input.rows.getD (offset + 2) 0
    if hasChanged requested current previous then
      positions := positions.push row.toUInt64
  return ⟨positions⟩

end ParserProofs.Runtime.IncrementalFileChanges
