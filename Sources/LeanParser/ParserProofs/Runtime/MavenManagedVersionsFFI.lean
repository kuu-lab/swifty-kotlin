import ParserProofs.MavenManagedVersions

/-!
Word-plan FFI for Maven dependency-management version merging.
Input layout: `[inheritedCount, explicitCount, bomCount]`, then inherited and
explicit entries as `[key, value]` pairs, then each BOM as
`[entryCount, key, value, ...]`. Keys and values are host-interned integer IDs.
Output is `[entryCount, key, value, ...]`, the priority-ordered association
list whose first-hit lookup is the merged `module → managed version` function.
-/

namespace ParserProofs.Runtime.MavenManagedVersionsFFI

open ParserProofs.MavenManagedVersions

@[extern "kswiftk_lean_word_plan_read_input"]
opaque mvReadInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque mvWriteOutput (context : USize) (index value : UInt64) : IO Unit

def mvReadAll (context : USize) (count : Nat) : IO (List UInt64) := do
  let mut words : Array UInt64 := #[]
  for index in [0:count] do
    words := words.push (mvReadInput context index.toUInt64)
  return words.toList

def mvTakeEntries : Nat → List UInt64 → List MVEntry → Option (List MVEntry × List UInt64)
  | 0, words, reversed => some (reversed.reverse, words)
  | count + 1, key :: value :: rest, reversed =>
    mvTakeEntries count rest ((key.toNat, value.toNat) :: reversed)
  | _ + 1, _, _ => none

def mvParseBOMs : Nat → List UInt64 → List (List MVEntry) → Option (List (List MVEntry))
  | 0, words, reversed =>
    if words.isEmpty then some reversed.reverse else none
  | count + 1, entryCount :: rest, reversed =>
    match mvTakeEntries entryCount.toNat rest [] with
    | none => none
    | some (entries, tail) => mvParseBOMs count tail (entries :: reversed)
  | _ + 1, _, _ => none

def mvParseInput (words : List UInt64) :
    Option (List MVEntry × List MVEntry × List (List MVEntry)) :=
  match words with
  | inheritedCount :: explicitCount :: bomCount :: rest =>
    match mvTakeEntries inheritedCount.toNat rest [] with
    | none => none
    | some (inherited, afterInherited) =>
      match mvTakeEntries explicitCount.toNat afterInherited [] with
      | none => none
      | some (explicit, afterExplicit) =>
        match mvParseBOMs bomCount.toNat afterExplicit [] with
        | none => none
        | some boms => some (inherited, explicit, boms)
  | _ => none

def mvEncodeEntries (entries : List MVEntry) : List UInt64 :=
  UInt64.ofNat entries.length :: entries.flatMap fun entry =>
    [UInt64.ofNat entry.1, UInt64.ofNat entry.2]

def mvWriteWords (context : USize) : List UInt64 → Nat → IO Unit
  | [], _ => pure ()
  | word :: rest, index => do
    mvWriteOutput context index.toUInt64 word
    mvWriteWords context rest (index + 1)

@[export kswiftk_lean_maven_managed_versions_compute]
def mvCompute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let input ← mvReadAll context inputCount.toNat
  match mvParseInput input with
  | none => return failure
  | some (inherited, explicit, boms) =>
    let encoded := mvEncodeEntries (mvMerge inherited explicit boms)
    mvWriteWords context encoded 0
    return UInt64.ofNat encoded.length

end ParserProofs.Runtime.MavenManagedVersionsFFI
