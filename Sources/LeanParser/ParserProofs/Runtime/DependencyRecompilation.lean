/-
Record-shaped dependency recompilation scan for the generated binding.
Input is `[fileCount, symbolCount, packageCount, changedCount, allCount,
changed..., allFiles..., fileRecords...]` where each record is
`[providedCount, provided..., dependedCount, depended..., hasPackage, package?,
wildcardCount, wildcards...]`. Affected positions index the allFiles order and
are emitted in the trailing array. Malformed input reports valid = 0.
-/
import ParserProofs.DependencyRecompilation

namespace ParserProofs.Runtime.DependencyRecompilation

open ParserProofs.DependencyRecompilation

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  positions : Array UInt64

private def readNatList (vals : Array UInt64) (cursor count limit inputCount : Nat) : Option (List Nat × Nat) :=
  let wordAt := fun index => (vals.getD index 0).toNat
  if cursor > inputCount || count > inputCount - cursor then none
  else
    let values := (List.range count).map fun offset => wordAt (cursor + offset)
    if values.any (· >= limit) then none
    else some (values, cursor + count)

private def readFileRecord (vals : Array UInt64) (cursor symbolCount packageCount inputCount : Nat) :
    Option (DGFile × Nat) :=
  let wordAt := fun index => (vals.getD index 0).toNat
  if cursor >= inputCount then none
  else
    let providedCount := wordAt cursor
    match readNatList vals (cursor + 1) providedCount symbolCount inputCount with
    | none => none
    | some (provided, afterProvided) =>
      if afterProvided >= inputCount then none
      else
        let dependedCount := wordAt afterProvided
        match readNatList vals (afterProvided + 1) dependedCount symbolCount inputCount with
        | none => none
        | some (depended, afterDepended) =>
          if afterDepended >= inputCount then none
          else
            let hasPackage := wordAt afterDepended
            let next := afterDepended + 1
            if hasPackage == 0 then
              readTail vals next none inputCount packageCount provided depended
            else if hasPackage == 1 then
              if next >= inputCount then none
              else
                let package := wordAt next
                if package >= packageCount then none
                else readTail vals (next + 1) (some package) inputCount packageCount provided depended
            else none
where
  readTail (vals : Array UInt64) (next : Nat) (package : Option Nat) (inputCount packageCount : Nat)
      (provided depended : List Nat) : Option (DGFile × Nat) :=
    let wordAt := fun index => (vals.getD index 0).toNat
    if next >= inputCount then none
    else
      let wildcardCount := wordAt next
      match readNatList vals (next + 1) wildcardCount packageCount inputCount with
      | none => none
      | some (wildcards, afterWildcards) =>
        some ({ provided := provided, depended := depended, package := package,
                wildcards := wildcards }, afterWildcards)

private def readInputData (vals : Array UInt64) :
    Option (Array DGFile × Nat × Nat × List Nat × Array Nat) :=
  let inputCount := vals.size
  let wordAt := fun index => (vals.getD index 0).toNat
  if inputCount < 5 then none
  else
    let fileCount := wordAt 0
    let symbolCount := wordAt 1
    let packageCount := wordAt 2
    let changedCount := wordAt 3
    let allCount := wordAt 4
    if packageCount == 0 then none
    else
      match readNatList vals 5 changedCount fileCount inputCount with
      | none => none
      | some (changed, afterChanged) =>
        match readNatList vals afterChanged allCount fileCount inputCount with
        | none => none
        | some (allFilesList, afterAll) =>
          let rec goFiles (cursor : Nat) (remaining : Nat) (files : Array DGFile) : Option (Array DGFile × Nat) :=
            match remaining with
            | 0 => some (files, cursor)
            | n + 1 =>
              match readFileRecord vals cursor symbolCount packageCount inputCount with
              | none => none
              | some (record, afterRecord) => goFiles afterRecord n (files.push record)
          termination_by remaining
          match goFiles afterAll fileCount (Array.mkEmpty fileCount) with
          | none => none
          | some (files, finalCursor) =>
            if finalCursor == inputCount then
              some (files, symbolCount, packageCount, changed, allFilesList.toArray)
            else none

-- @describe word
def run (input : Input) : Result :=
  match readInputData input.words with
  | none => ⟨0, #[]⟩
  | some (files, symbolCount, packageCount, changed, allFiles) =>
    ⟨1, ((dgAffectedPositions files symbolCount packageCount changed allFiles).map Nat.toUInt64).toArray⟩

end ParserProofs.Runtime.DependencyRecompilation
