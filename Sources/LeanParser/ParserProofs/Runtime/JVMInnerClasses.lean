import Std.Data.HashMap.Basic
import Std.Data.HashSet.Basic

namespace ParserProofs.Runtime.JVMInnerClasses

structure ScanInput where
  -- Reference IDs, direct child IDs, then sparse name groups:
  -- name ID, row count, (declaration index, outer ID)*. Zero means no outer.
  words : Array UInt64
  referenceCount : UInt64
  childCount : UInt64
  owner : UInt64
  root : UInt64
  emittedCount : UInt64

inductive Status where
  | selected
  | needsRows
  | malformed
  deriving BEq, Repr

structure ScanResult where
  status : Status
  indices : Array UInt64
  deriving BEq, Repr

def available (input : ScanInput) (name : UInt64) : Bool :=
  name != 0 && (name == input.root || name <= input.emittedCount)

-- @describe word
def run (input : ScanInput) : ScanResult := Id.run do
  let start := input.referenceCount.toNat + input.childCount.toNat
  if start > input.words.size then return ⟨.malformed, #[]⟩
  let mut rows : Std.HashMap UInt64 (Array (UInt64 × UInt64)) := {}
  let mut cursor := start
  for _ in [:(input.words.size - start) / 2] do
    if cursor == input.words.size then break
    let some name := input.words[cursor]? | return ⟨.malformed, #[]⟩
    let some count := input.words[cursor + 1]? | return ⟨.malformed, #[]⟩
    cursor := cursor + 2
    if rows.contains name || cursor + 2 * count.toNat > input.words.size then
      return ⟨.malformed, #[]⟩
    let mut group := #[]
    for _ in [:count.toNat] do
      group := group.push (input.words[cursor]!, input.words[cursor + 1]!)
      cursor := cursor + 2
    rows := rows.insert name group
  if cursor != input.words.size then return ⟨.malformed, #[]⟩
  let seeds := if available input input.owner then start else input.referenceCount.toNat
  let mut pending := (input.words.extract 0 seeds).push input.owner
  let mut visited : Std.HashSet UInt64 := {}
  let mut missing := #[]
  let mut selected := #[]
  -- Each group is visited at most once and each of its rows can enqueue one outer.
  for _ in [:pending.size + (input.words.size - start) / 2] do
    if pending.isEmpty then break
    let name := pending.back!
    pending := pending.pop
    if name == 0 || visited.contains name then continue
    visited := visited.insert name
    match rows[name]? with
    | none => missing := missing.push name
    | some group =>
      for (index, outer) in group do
        if outer != 0 then
          if !available input outer then continue
          pending := pending.push outer
        selected := selected.push index
  if !missing.isEmpty then return ⟨.needsRows, missing⟩
  return ⟨.selected, selected.qsort (· < ·)⟩

end ParserProofs.Runtime.JVMInnerClasses
