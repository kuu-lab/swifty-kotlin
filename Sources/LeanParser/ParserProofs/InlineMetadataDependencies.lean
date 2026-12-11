import ParserProofs.CoroutineReachability
import Std.Data.HashMap

namespace ParserProofs.InlineMetadataDependencies

open CoroutineReachability (Graph Reachable blockOrder mem_blockOrder)

def isSymbol (node : UInt64) : Bool :=
  node &&& 1 == 0

private structure Snapshot where
  indices : Std.HashMap UInt64 Nat := {}
  nodes : Array UInt64 := #[0]
  rows : Array (Option (List Nat)) := #[none]
  symbols : List Nat := []
  types : List Nat := []

private def Snapshot.enqueue (snapshot : Snapshot) (node : UInt64) : Snapshot × Nat :=
  match snapshot.indices[node]? with
  | some index =>
    if isSymbol node then
      (snapshot, index)
    else
      ({snapshot with types := index :: snapshot.types}, index)
  | none =>
    let index := snapshot.nodes.size
    let snapshot := {snapshot with
      indices := snapshot.indices.insert node index
      nodes := snapshot.nodes.push node
      rows := snapshot.rows.push none}
    if isSymbol node then
      ({snapshot with symbols := index :: snapshot.symbols}, index)
    else
      ({snapshot with types := index :: snapshot.types}, index)

private def Snapshot.addRow (snapshot : Snapshot) (index : Nat) (targets : Array UInt64) : Snapshot := Id.run do
  let mut result := snapshot
  let mut row := []
  for target in targets do
    let (next, targetIndex) := result.enqueue target
    result := next
    row := targetIndex :: row
  return {result with rows := result.rows.setIfInBounds index (some row)}

def requiredSymbols (graph : Graph) (nodes : Array UInt64) : List UInt64 :=
  (blockOrder graph).filterMap fun index =>
    if index = 0 then none
    else (nodes[index]?).filter isSymbol

theorem mem_requiredSymbols {graph : Graph} {nodes : Array UInt64} {node : UInt64} :
    node ∈ requiredSymbols graph nodes ↔
      ∃ index, Reachable graph index ∧ index ≠ 0 ∧ nodes[index]? = some node ∧ isSymbol node = true := by
  simp only [requiredSymbols, List.mem_filterMap, mem_blockOrder]
  constructor
  · rintro ⟨index, reachable, output⟩
    split at output
    · contradiction
    · rename_i nonroot
      obtain ⟨lookup, symbol⟩ := Option.filter_eq_some_iff.mp output
      exact ⟨index, reachable, nonroot, Option.mem_def.mp lookup, symbol⟩
  · rintro ⟨index, reachable, nonroot, lookup, symbol⟩
    exact ⟨index, reachable, by simp [nonroot, lookup, symbol]⟩

/-- Materialize only the rows requested by the inline roots. The two LIFO
worklists preserve the order in which the caller's lazy Sema metadata is read:
symbols are marked on enqueue and always drained before expanding a type.
Type duplicates stay pending until their first expansion. -/
def collectM [Monad m] (roots : Array UInt64) (readRow : UInt64 → m (Array UInt64)) :
    m (List UInt64) := do
  let mut snapshot := ({} : Snapshot).addRow 0 roots
  repeat
    let index ← match snapshot.symbols, snapshot.types with
      | index :: rest, _ =>
        snapshot := {snapshot with symbols := rest}
        pure index
      | [], index :: rest =>
        snapshot := {snapshot with types := rest}
        pure index
      | [], [] => break
    if (snapshot.rows[index]?).join.isNone then
      let targets ← readRow snapshot.nodes[index]!
      snapshot := snapshot.addRow index targets
  return requiredSymbols (snapshot.rows.map (·.getD [])) snapshot.nodes

end ParserProofs.InlineMetadataDependencies
