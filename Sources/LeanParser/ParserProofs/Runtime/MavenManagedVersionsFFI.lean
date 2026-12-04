import ParserProofs.MavenManagedVersions

set_option warningAsError true

namespace ParserProofs.Runtime.MavenManagedVersionsFFI

open ParserProofs.MavenManagedVersions

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

private def readCount (context : USize) (inputCount index : Nat) (label : String) : IO Nat := do
  if index >= inputCount then
    throw (IO.userError s!"Maven managed versions expects {label}")
  return (readInput context (UInt64.ofNat index)).toNat

private def readBytes (context : USize) (inputCount start length : Nat) : IO MVBytes := do
  if start > inputCount || length > inputCount - start then
    throw (IO.userError "Maven managed versions input ended inside a string")
  let mut reversed : MVBytes := []
  for offset in [:length] do
    let word := readInput context (UInt64.ofNat (start + offset))
    if word > 255 then
      throw (IO.userError "Maven managed versions input is not a byte sequence")
    reversed := word.toUInt8 :: reversed
  return reversed.reverse

private def readEntry (context : USize) (inputCount index : Nat) : IO (MVEntry × Nat) := do
  let groupLength ← readCount context inputCount index "a group byte count"
  let group ← readBytes context inputCount (index + 1) groupLength
  let artifactIndex := index + 1 + groupLength
  let artifactLength ← readCount context inputCount artifactIndex "an artifact byte count"
  let artifact ← readBytes context inputCount (artifactIndex + 1) artifactLength
  let versionIndex := artifactIndex + 1 + artifactLength
  let versionLength ← readCount context inputCount versionIndex "a version byte count"
  let version ← readBytes context inputCount (versionIndex + 1) versionLength
  return (((group, artifact), version), versionIndex + 1 + versionLength)

private def readEntries (context : USize) (inputCount index count : Nat) : IO (MVEntries × Nat) := do
  let mut current := index
  let mut reversed : MVEntries := []
  for _ in [:count] do
    let (entry, next) ← readEntry context inputCount current
    reversed := entry :: reversed
    current := next
  return (reversed.reverse, current)

private def encodeBytes (bytes : MVBytes) : List UInt64 :=
  [UInt64.ofNat bytes.length] ++ bytes.map fun byte => UInt64.ofNat byte.toNat

private def encodeEntry (entry : MVEntry) : List UInt64 :=
  encodeBytes entry.1.1 ++ encodeBytes entry.1.2 ++ encodeBytes entry.2

/-- Input entries are length-prefixed UTF-8 `(group, artifact, version)` triples:
    inherited count/entries, explicit count/entries, then BOM count and per-BOM
    count/entries. Output is one count followed by merged entries. -/
@[export kswiftk_lean_maven_managed_versions_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let total := inputCount.toNat
  let inheritedCount ← readCount context total 0 "an inherited entry count"
  let (inherited, explicitIndex) ← readEntries context total 1 inheritedCount
  let explicitCount ← readCount context total explicitIndex "an explicit entry count"
  let (explicit, bomCountIndex) ← readEntries context total (explicitIndex + 1) explicitCount
  let bomCount ← readCount context total bomCountIndex "a BOM count"
  let mut index := bomCountIndex + 1
  let mut reversedBoms : List MVEntries := []
  for _ in [:bomCount] do
    let entryCount ← readCount context total index "a BOM entry count"
    let (entries, next) ← readEntries context total (index + 1) entryCount
    reversedBoms := entries :: reversedBoms
    index := next
  if index != total then
    throw (IO.userError "Maven managed versions input has trailing words")
  let merged := mvMerge inherited explicit reversedBoms.reverse
  writeAll context ([UInt64.ofNat merged.length] ++ merged.flatMap encodeEntry)

end ParserProofs.Runtime.MavenManagedVersionsFFI
