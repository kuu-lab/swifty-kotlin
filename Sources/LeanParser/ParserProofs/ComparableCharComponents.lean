set_option warningAsError true

namespace ParserProofs.ComparableCharComponents

def findRoot (parents : Array Nat) (x : Nat) : Nat → Nat
  | 0 => x
  | fuel + 1 =>
    let parent := parents.getD x x
    if parent == x then x else findRoot parents parent fuel

def unionNodes (parents : Array Nat) (a b : Nat) : Array Nat :=
  let rootA := findRoot parents a (parents.size + 1)
  let rootB := findRoot parents b (parents.size + 1)
  if rootA == rootB then parents else parents.set! rootB rootA

def buildParents (count : Nat) (edges : List (Nat × Nat)) : Array Nat :=
  edges.foldl (fun parents edge => unionNodes parents edge.1 edge.2) (List.range count).toArray

def selectIndices (count : Nat) (edges : List (Nat × Nat)) (bad : List Nat) : List Nat :=
  let parents := buildParents count edges
  let nodes := List.range count
  nodes.filter fun index =>
    let root := findRoot parents index (parents.size + 1)
    !nodes.any fun other =>
      bad.any (· == other) && findRoot parents other (parents.size + 1) == root

theorem chain_without_escape_is_accepted_instance :
    selectIndices 4 [(0, 1), (1, 2)] [] = [0, 1, 2, 3] := by
  native_decide

theorem cycle_escape_rejects_whole_component_instance :
    selectIndices 4 [(0, 1), (1, 2), (2, 0)] [1] = [3] := by
  native_decide

theorem isolated_escape_rejects_only_isolated_node_instance :
    selectIndices 3 [(0, 1)] [2] = [0, 1] := by
  native_decide

theorem chain_tail_capture_rejects_chain_but_not_isolated_instance :
    selectIndices 4 [(0, 1), (1, 2)] [2] = [3] := by
  native_decide

theorem edge_order_does_not_change_selection_instance :
    selectIndices 5 [(2, 1), (0, 1), (3, 4)] [4] =
      selectIndices 5 [(3, 4), (1, 2), (1, 0)] [4] := by
  native_decide

end ParserProofs.ComparableCharComponents
