/-
Record-shaped top-level function reachability for the generated scan binding.
Input is `[nameCount, rootCount, candidateCount, roots..., candidates...]` where
each candidate is `[name, occurrenceCount, occurrences...]`. Omitted candidate
positions are emitted in the trailing array. Malformed input reports valid = 0.
-/
import ParserProofs.TopLevelFunctionReachability

namespace ParserProofs.Runtime.TopLevelFunctionReachability

open ParserProofs.TopLevelFunctionReachability

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  omitted : Array UInt64

private def readRoots (vals : Array UInt64) (cursor count nameCount : Nat) : Option (List Nat × Nat) :=
  let inputCount := vals.size
  let wordAt := fun index => (vals.getD index 0).toNat
  if count > inputCount - min cursor inputCount then none
  else
    let roots := (List.range count).map fun offset => wordAt (cursor + offset)
    if roots.any (· >= nameCount) then none
    else some (roots, cursor + count)

private def readUnits (vals : Array UInt64) (cursor count nameCount : Nat) : Option (Array TLRUnit × Nat) :=
  let inputCount := vals.size
  let wordAt := fun index => (vals.getD index 0).toNat
  let rec go (next : Nat) (remaining : Nat) (units : Array TLRUnit) : Option (Array TLRUnit × Nat) :=
    match remaining with
    | 0 => some (units, next)
    | n + 1 =>
      if next + 2 > inputCount then none
      else
        let name := wordAt next
        let occurrenceCount := wordAt (next + 1)
        if name >= nameCount then none
        else
          let afterHeader := next + 2
          if occurrenceCount > inputCount - afterHeader then none
          else
            let occurrences := (List.range occurrenceCount).map fun offset => wordAt (afterHeader + offset)
            if occurrences.any (· >= nameCount) then none
            else
              go (afterHeader + occurrenceCount) n
                (units.push ({ name := name, occurrences := occurrences } : TLRUnit))
  termination_by remaining
  go cursor count (Array.mkEmpty count)

-- @describe word
def run (input : Input) : Result :=
  let vals := input.words
  let count := vals.size
  if count < 3 then ⟨0, #[]⟩
  else
    let wordAt := fun index => (vals.getD index 0).toNat
    let nameCount := wordAt 0
    let rootCount := wordAt 1
    let candidateCount := wordAt 2
    match readRoots vals 3 rootCount nameCount with
    | none => ⟨0, #[]⟩
    | some (roots, afterRoots) =>
      match readUnits vals afterRoots candidateCount nameCount with
      | none => ⟨0, #[]⟩
      | some (units, afterUnits) =>
        if afterUnits != count then ⟨0, #[]⟩
        else
          ⟨1, ((tlrOmittedPositions nameCount roots units).map Nat.toUInt64).toArray⟩

end ParserProofs.Runtime.TopLevelFunctionReachability
