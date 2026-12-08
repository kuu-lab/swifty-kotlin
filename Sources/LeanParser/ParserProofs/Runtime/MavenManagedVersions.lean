/-
Record-shaped Maven managed-version merge for the generated scan binding.
Input is `[inheritedCount, entries..., explicitCount, entries..., bomCount,
(entryCount, entries...)...]` where each entry is three length-prefixed UTF-8
byte strings (group, artifact, version). The trailing array reproduces the
original `[count, merged entries...]` encoding. Malformed input reports
valid = 0.
-/
import ParserProofs.MavenManagedVersions

namespace ParserProofs.Runtime.MavenManagedVersions

open ParserProofs.MavenManagedVersions

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

private def encodeBytes (bytes : MVBytes) : List UInt64 :=
  [UInt64.ofNat bytes.length] ++ bytes.map fun byte => UInt64.ofNat byte.toNat

private def encodeEntry (entry : MVEntry) : List UInt64 :=
  encodeBytes entry.1.1 ++ encodeBytes entry.1.2 ++ encodeBytes entry.2

private def readBytes (vals : Array UInt64) (start length : Nat) : Option MVBytes :=
  let inputCount := vals.size
  if start > inputCount || length > inputCount - start then none
  else
    let words := (List.range length).map fun offset => vals.getD (start + offset) 0
    if words.any fun word => word > 255 then none
    else some (words.map fun word => word.toUInt8)

private def readEntry (vals : Array UInt64) (index : Nat) : Option (MVEntry × Nat) :=
  let wordAt := fun i => (vals.getD i 0).toNat
  let inputCount := vals.size
  if index >= inputCount then none
  else
    let groupLength := wordAt index
    match readBytes vals (index + 1) groupLength with
    | none => none
    | some group =>
      let artifactIndex := index + 1 + groupLength
      if artifactIndex >= inputCount then none
      else
        let artifactLength := wordAt artifactIndex
        match readBytes vals (artifactIndex + 1) artifactLength with
        | none => none
        | some artifact =>
          let versionIndex := artifactIndex + 1 + artifactLength
          if versionIndex >= inputCount then none
          else
            let versionLength := wordAt versionIndex
            match readBytes vals (versionIndex + 1) versionLength with
            | none => none
            | some version =>
              some (((group, artifact), version), versionIndex + 1 + versionLength)

private def readEntries (vals : Array UInt64) (index count : Nat) : Option (MVEntries × Nat) :=
  let rec go (cursor : Nat) (remaining : Nat) (acc : MVEntries) : Option (MVEntries × Nat) :=
    match remaining with
    | 0 => some (acc.reverse, cursor)
    | n + 1 =>
      match readEntry vals cursor with
      | none => none
      | some (entry, next) => go next n (entry :: acc)
  termination_by remaining
  go index count []

private def readCount (vals : Array UInt64) (index : Nat) : Option Nat :=
  if index >= vals.size then none
  else some (vals.getD index 0).toNat

-- @describe word
def run (input : Input) : Result :=
  let vals := input.words
  let total := vals.size
  match readCount vals 0 with
  | none => ⟨0, #[]⟩
  | some inheritedCount =>
    match readEntries vals 1 inheritedCount with
    | none => ⟨0, #[]⟩
    | some (inherited, explicitIndex) =>
      match readCount vals explicitIndex with
      | none => ⟨0, #[]⟩
      | some explicitCount =>
        match readEntries vals (explicitIndex + 1) explicitCount with
        | none => ⟨0, #[]⟩
        | some (explicit, bomCountIndex) =>
          match readCount vals bomCountIndex with
          | none => ⟨0, #[]⟩
          | some bomCount =>
            let rec goBoms (index : Nat) (remaining : Nat) (acc : List MVEntries) : Option (List MVEntries × Nat) :=
              match remaining with
              | 0 => some (acc.reverse, index)
              | n + 1 =>
                match readCount vals index with
                | none => none
                | some entryCount =>
                  match readEntries vals (index + 1) entryCount with
                  | none => none
                  | some (entries, next) => goBoms next n (entries :: acc)
            termination_by remaining
            match goBoms (bomCountIndex + 1) bomCount [] with
            | none => ⟨0, #[]⟩
            | some (boms, finalIndex) =>
              if finalIndex != total then ⟨0, #[]⟩
              else
                let merged := mvMerge inherited explicit boms
                ⟨1, (([UInt64.ofNat merged.length] ++ merged.flatMap encodeEntry) : List UInt64).toArray⟩

end ParserProofs.Runtime.MavenManagedVersions
