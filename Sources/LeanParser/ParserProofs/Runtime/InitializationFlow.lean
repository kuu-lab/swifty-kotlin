import ParserProofs.ClassInitializationAndFlowPlans
import Std.Data.HashSet.Basic

namespace ParserProofs.Runtime.InitializationFlow

open ParserProofs.InitializationFlow Std

structure ScanInput where
  words : Array UInt64
  catchEntry : Bool

structure ScanResult where
  valid : Bool
  states : Array UInt64

-- Input: left path count, followed by left then right records of
-- (exit key, possible block count, definite block count, possible blocks, definite blocks).
-- Each block is (symbol ID divided by 64, bit mask). Output states follow right input order
-- and omit the exit keys. Catch mode emits one state using the entry's definite fields.
private def readFields (words : Array UInt64) (start count : Nat) : Fields := Id.run do
  let mut fields : Fields := ∅
  for i in [0:count] do
    let offset := start + i * 2
    let mask := words.getD (offset + 1) 0
    if mask != 0 then
      fields := fields.insert (words.getD offset 0) mask
  return fields

private def readPath (words : Array UInt64) (start : Nat) : Option (UInt64 × State × Nat) := do
  let exit ← words[start]?
  let possibleCount ← words[start + 1]?
  let definiteCount ← words[start + 2]?
  let possibleStart := start + 3
  let definiteStart := possibleStart + 2 * possibleCount.toNat
  let stop := definiteStart + 2 * definiteCount.toNat
  if stop > words.size then
    none
  else
    some (exit, ⟨readFields words possibleStart possibleCount.toNat,
                readFields words definiteStart definiteCount.toNat⟩, stop)

private def writeState (words : Array UInt64) (state : State) : Array UInt64 :=
  let header := (words.push state.possible.size.toUInt64).push state.definite.size.toUInt64
  let possible := state.possible.fold (init := header) fun acc block mask => (acc.push block).push mask
  state.definite.fold (init := possible) fun acc block mask => (acc.push block).push mask

private def mergePaths (words : Array UInt64) (catchEntry : Bool) : Option (Array UInt64) := do
  let count ← words[0]?
  if count.toNat > (words.size - 1) / 3 then
    return ← none
  let mut left : Paths := ∅
  let mut offset := 1
  for _ in [0:count.toNat] do
    let (exit, state, next) ← readPath words offset
    left := left.insert exit state
    offset := next
  let mut result := #[]
  let entry ← if catchEntry then left[(0 : UInt64)]? else some ⟨∅, ∅⟩
  let mut caught := entry.possible
  let mut seen : HashSet UInt64 := ∅
  -- Every record consumes at least three words, including records for empty states.
  for _ in [0:(words.size - offset) / 3] do
    if offset == words.size then
      break
    let (exit, state, next) ← readPath words offset
    if catchEntry then
      caught := joinPossible caught state.possible
    else
      if seen.contains exit then
        return ← none
      seen := seen.insert exit
      result := writeState result (joinAt left exit state)
    offset := next
  if offset != words.size then
    none
  else
    some (if catchEntry then writeState #[] ⟨caught, entry.definite⟩ else result)

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match mergePaths input.words input.catchEntry with
  | some states => ⟨true, states⟩
  | none => ⟨false, #[]⟩

end ParserProofs.Runtime.InitializationFlow
