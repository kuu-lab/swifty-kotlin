import ParserProofs.TypeAliasToDisplay
import Std.Data.HashMap

set_option warningAsError true

-- Sections preserve the source modules' local opens.

section
namespace ParserProofs.Runtime.TypeAliasEntry

structure Input where
  visited : Array UInt64
  symbol : UInt64
  depth : UInt32
  limit : UInt32

structure Result where
  decision : TypeAliasExpansion.EntryDecision

-- @describe word ParserProofs.Runtime.TypeAliasEntry.run
def run (input : Input) : Result :=
  ⟨TypeAliasExpansion.enter input.symbol input.visited input.depth.toNat input.limit.toNat⟩

end ParserProofs.Runtime.TypeAliasEntry
end

section
namespace ParserProofs.Runtime.TypeAliasTarget

structure Input where
  isAlias : Bool
  isExpect : Bool
  actualKind : TypeAliasExpansion.ActualKind
  nullable : Bool

structure Result where
  route : UInt8
  makeNullable : Bool

-- @describe scalar ParserProofs.Runtime.TypeAliasTarget.run
def run (input : Input) : Result :=
  match TypeAliasExpansion.target input.isAlias input.isExpect input.actualKind input.nullable with
  | .keep => ⟨0, false⟩
  | .followAlias nullable => ⟨1, nullable⟩
  | .useActualClass => ⟨2, false⟩
  | .followActualAlias nullable => ⟨3, nullable⟩

end ParserProofs.Runtime.TypeAliasTarget
end

/-
Input: aliasCount, typeCount, then (symbol, root) per alias and
(symbol, childCount, children...) per reachable type. Type references are
one-based. A zero child is a star projection or absent receiver. A zero
symbol marks a non-nominal type. Output: valid flag then cyclic alias indices.
-/

open ParserProofs.TypeAliasCycles

namespace ParserProofs.Runtime.TypeAliasCycles

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  valid : UInt8
  cyclic : Array UInt64

private def wordAt (words : Array UInt64) (index : Nat) : Nat :=
  (words.getD index 0).toNat

private def dependencyGraph (words : Array UInt64) (aliasCount : Nat) : Option Graph := do
  let typeCount := wordAt words 1
  if 2 + 2 * (aliasCount + typeCount) > words.size then none
  let mut aliasBySymbol : Std.HashMap UInt64 Nat := {}
  let mut graph := #[]
  for alias in [:aliasCount] do
    let symbol := words.getD (2 + 2 * alias) 0
    let root := wordAt words (3 + 2 * alias)
    if symbol == 0 || aliasBySymbol.contains symbol || root == 0 || root > typeCount then none
    aliasBySymbol := aliasBySymbol.insert symbol alias
    graph := graph.push [aliasCount + (root - 1)]
  let mut cursor := 2 + 2 * aliasCount
  for _ in [:typeCount] do
    if cursor + 2 > words.size then none
    let symbol := words.getD cursor 0
    let childCount := wordAt words (cursor + 1)
    cursor := cursor + 2
    if cursor + childCount > words.size then none
    let mut targets := (aliasBySymbol[symbol]?).toList
    for index in [cursor:cursor + childCount] do
      let child := wordAt words index
      if child > typeCount then none
      if child != 0 then
        targets := (aliasCount + (child - 1)) :: targets
    cursor := cursor + childCount
    graph := graph.push targets
  if cursor == words.size then some graph else none

private def detectCyclicAliasesFast (graph : Graph) (aliasCount : Nat) : Array UInt64 := Id.run do
  let n := graph.size
  let mut outDeg : Array Nat := Array.replicate n 0
  let mut revAdj : Array (Array Nat) := Array.replicate n #[]
  for u in [:n] do
    let mut deg : Nat := 0
    for v in graph[u]! do
      if v < n then
        deg := deg + 1
        revAdj := revAdj.modify v (·.push u)
    outDeg := outDeg.set! u deg

  let mut queue : Array Nat := #[]
  for u in [:n] do
    if outDeg[u]! == 0 then
      queue := queue.push u

  let mut head : Nat := 0
  while head < queue.size do
    let v := queue[head]!
    head := head + 1
    for u in revAdj[v]! do
      let d := outDeg[u]!
      if d > 0 then
        let nd := d - 1
        outDeg := outDeg.set! u nd
        if nd == 0 then
          queue := queue.push u

  let limit := min aliasCount n
  let mut cyclic : Array UInt64 := #[]
  for u in [:limit] do
    if outDeg[u]! > 0 then
      cyclic := cyclic.push (UInt64.ofNat u)
  return cyclic

-- @describe word ParserProofs.Runtime.TypeAliasCycles.run
def run (input : ScanInput) : ScanResult :=
  let aliasCount := wordAt input.words 0
  match dependencyGraph input.words aliasCount with
  | none => ⟨0, #[]⟩
  | some graph =>
    ⟨1, detectCyclicAliasesFast graph aliasCount⟩

end ParserProofs.Runtime.TypeAliasCycles
