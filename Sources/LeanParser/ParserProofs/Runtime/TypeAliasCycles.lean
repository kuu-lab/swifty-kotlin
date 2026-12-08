/-
Input: aliasCount, typeCount, then (symbol, root) per alias and
(symbol, childCount, children...) per reachable type. Type references are
one-based. A zero child is a star projection or absent receiver. A zero
symbol marks a non-nominal type. Output: valid flag then cyclic alias indices.
-/
import ParserProofs.TypeAliasCycles
import Std.Data.HashMap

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

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let aliasCount := wordAt input.words 0
  match dependencyGraph input.words aliasCount with
  | none => ⟨0, #[]⟩
  | some graph =>
    -- The structural type edges form a DAG. Every cycle passes through an alias.
    let cyclic := (detect graph).takeWhile (· < aliasCount)
    ⟨1, (cyclic.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.TypeAliasCycles
