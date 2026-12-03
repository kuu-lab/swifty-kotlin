import ParserProofs.CoroutineReachability

namespace ParserProofs.TopLevelFunctionReachability

structure TLRUnit where
  name : Nat
  occurrences : List Nat

private def tlrAbsent : TLRUnit := { name := 0, occurrences := [] }

private def tlrUnitAt (units : Array TLRUnit) (position : Nat) : TLRUnit :=
  (units[position]?).getD tlrAbsent

private def tlrAddEdge (graph : CoroutineReachability.Graph) (source target : Nat) :
    CoroutineReachability.Graph :=
  let row := graph[source]?.getD []
  graph.setIfInBounds source (target :: row)

private def tlrAddRoot (graph : CoroutineReachability.Graph) (nameCount name : Nat) :
    CoroutineReachability.Graph :=
  if name < nameCount then
    tlrAddEdge graph 0 (name + 1)
  else
    graph

private def tlrAddOccurrence (graph : CoroutineReachability.Graph) (nameCount source occurrence : Nat) :
    CoroutineReachability.Graph :=
  if source < nameCount && occurrence < nameCount then
    tlrAddEdge graph (source + 1) (occurrence + 1)
  else
    graph

/-- Name-level graph used by the legacy worklist. Node 0 is the artificial root,
and name `n` is node `n + 1`. Every seed name is a successor of the root; every
name occurring in a candidate with name `source` is a successor of `source`.
Overloads therefore share both incoming reachability and outgoing edges. -/
def tlrGraph (nameCount : Nat) (roots : List Nat) (units : Array TLRUnit) :
    CoroutineReachability.Graph :=
  let base := Array.replicate (nameCount + 1) []
  let withRoots := roots.foldl (fun graph name => tlrAddRoot graph nameCount name) base
  units.foldl (fun graph unit =>
    unit.occurrences.foldl (fun inner occurrence =>
      tlrAddOccurrence inner nameCount unit.name occurrence) graph) withRoots

/-- Whether the candidate at `position` is reachable through the name graph. -/
def tlrReachable (nameCount : Nat) (roots : List Nat) (units : Array TLRUnit) (position : Nat) : Bool :=
  (tlrUnitAt units position).name + 1 ∈
    CoroutineReachability.blockOrder (tlrGraph nameCount roots units)

def tlrReachablePositions (nameCount : Nat) (roots : List Nat) (units : Array TLRUnit) : List Nat :=
  (List.range units.size).filter fun position => tlrReachable nameCount roots units position

/-- Current candidate positions whose bodies can be omitted. -/
def tlrOmittedPositions (nameCount : Nat) (roots : List Nat) (units : Array TLRUnit) : List Nat :=
  (List.range units.size).filter fun position => !tlrReachable nameCount roots units position

theorem mem_tlrReachablePositions {nameCount : Nat} {roots : List Nat} {units : Array TLRUnit}
    {position : Nat} :
    position ∈ tlrReachablePositions nameCount roots units ↔
      position < units.size ∧ tlrReachable nameCount roots units position = true := by
  simp [tlrReachablePositions]

theorem mem_tlrOmittedPositions {nameCount : Nat} {roots : List Nat} {units : Array TLRUnit}
    {position : Nat} :
    position ∈ tlrOmittedPositions nameCount roots units ↔
      position < units.size ∧ tlrReachable nameCount roots units position = false := by
  simp [tlrOmittedPositions]

/-- Reachable and omitted positions are disjoint. -/
theorem tlr_reachable_not_omitted {nameCount : Nat} {roots : List Nat} {units : Array TLRUnit}
    {position : Nat} :
    position ∈ tlrReachablePositions nameCount roots units →
      position ∈ tlrOmittedPositions nameCount roots units → False := by
  intro reachable omitted
  have reach := (mem_tlrReachablePositions.mp reachable).2
  have omittedEq := (mem_tlrOmittedPositions.mp omitted).2
  rw [reach] at omittedEq
  contradiction

/-- Every candidate position is either reachable or omitted. -/
theorem tlr_reachable_or_omitted {nameCount : Nat} {roots : List Nat} {units : Array TLRUnit}
    {position : Nat} (valid : position < units.size) :
    position ∈ tlrReachablePositions nameCount roots units ∨
      position ∈ tlrOmittedPositions nameCount roots units := by
  cases reachable : tlrReachable nameCount roots units position
  · exact Or.inr (mem_tlrOmittedPositions.mpr ⟨valid, reachable⟩)
  · exact Or.inl (mem_tlrReachablePositions.mpr ⟨valid, reachable⟩)

/-- Reachability depends only on the candidate's name, so overloads with the same
name receive the same verdict. -/
theorem tlr_same_name_same_reachability {nameCount : Nat} {roots : List Nat} {units : Array TLRUnit}
    {left right : Nat}
    (same : (tlrUnitAt units left).name = (tlrUnitAt units right).name) :
    tlrReachable nameCount roots units left = tlrReachable nameCount roots units right := by
  simp [tlrReachable, same]

/-- The boolean verdict is exactly reachability from the artificial root in the
finite name graph. The graph traversal itself is the proved terminating
`CoroutineReachability.blockOrder` traversal, so mutually recursive cycles do not
make the search diverge. -/
theorem tlr_reachable_iff_graph_reachable {nameCount : Nat} {roots : List Nat}
    {units : Array TLRUnit} {position : Nat} :
    tlrReachable nameCount roots units position = true ↔
      CoroutineReachability.Reachable (tlrGraph nameCount roots units)
        ((tlrUnitAt units position).name + 1) := by
  simp [tlrReachable, CoroutineReachability.mem_blockOrder]

theorem tlrOmittedPositions_sorted (nameCount : Nat) (roots : List Nat) (units : Array TLRUnit) :
    (tlrOmittedPositions nameCount roots units).Pairwise (· < ·) :=
  List.Pairwise.sublist List.filter_sublist List.pairwise_lt_range

end ParserProofs.TopLevelFunctionReachability
