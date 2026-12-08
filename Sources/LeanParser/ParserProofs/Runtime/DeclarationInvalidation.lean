/-
Record-shaped declaration invalidation scan for the generated binding.
Input is `[idCount, hashCount, currentCount, previousCount, units...]` where each
unit is `[id, signatureHash, bodyHash, referenceCount, references...]` and the
two sections are back to back. The invalidated ids are emitted in the trailing
array. Malformed input reports valid = 0.
-/
import ParserProofs.DeclarationInvalidation

namespace ParserProofs.Runtime.DeclarationInvalidation

open ParserProofs.DeclarationInvalidation

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  invalidated : Array UInt64

private def readUnits (vals : Array UInt64) (cursor count idCount hashCount : Nat) :
    Option (Array DIUnit × Nat) :=
  let inputCount := vals.size
  let wordAt := fun index => (vals.getD index 0).toNat
  let rec go (next : Nat) (remaining : Nat) (units : Array DIUnit) : Option (Array DIUnit × Nat) :=
    match remaining with
    | 0 => some (units, next)
    | n + 1 =>
      if next + 4 > inputCount then none
      else
        let id := wordAt next
        let signatureHash := wordAt (next + 1)
        let bodyHash := wordAt (next + 2)
        let referenceCount := wordAt (next + 3)
        if id >= idCount || signatureHash >= hashCount || bodyHash >= hashCount then none
        else
          let afterHeader := next + 4
          if referenceCount > inputCount - afterHeader then none
          else
            let references := (List.range referenceCount).map fun offset => wordAt (afterHeader + offset)
            if references.any (· >= idCount) then none
            else
              go (afterHeader + referenceCount) n
                (units.setIfInBounds id ({ present := true, signatureHash := signatureHash, bodyHash := bodyHash, references := references } : DIUnit))
  termination_by remaining
  go cursor count (Array.replicate idCount diAbsent)

-- @describe word
def run (input : Input) : Result :=
  let vals := input.words
  let count := vals.size
  if count < 4 then ⟨0, #[]⟩
  else
    let wordAt := fun index => (vals.getD index 0).toNat
    let idCount := wordAt 0
    let hashCount := wordAt 1
    let currentCount := wordAt 2
    let previousCount := wordAt 3
    match readUnits vals 4 currentCount idCount hashCount with
    | none => ⟨0, #[]⟩
    | some (current, afterCurrent) =>
      match readUnits vals afterCurrent previousCount idCount hashCount with
      | none => ⟨0, #[]⟩
      | some (previous, afterPrevious) =>
        if afterPrevious != count || current.size != previous.size then ⟨0, #[]⟩
        else
          ⟨1, ((diInvalidated current previous).map Nat.toUInt64).toArray⟩

end ParserProofs.Runtime.DeclarationInvalidation
