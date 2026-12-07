import Std.Data.HashSet

set_option warningAsError true

namespace ParserProofs.ParcelizeEligibility

structure GraphNode where
  fqName : String
  simpleName : String
  edges : List Nat
  deriving Repr

def actionSynthesize := 1
def actionMissingParcelable := 484
def actionUnsupportedKind := 485
def actionInnerClass := 486

def nodeAt : List GraphNode → Nat → Option GraphNode
  | [], _ => none
  | node :: _, 0 => some node
  | _ :: rest, n + 1 => nodeAt rest n

def enqueueNew (edges queue visited : List Nat) : List Nat :=
  edges.foldl (fun acc edge =>
    if acc.contains edge || visited.contains edge then acc else acc ++ [edge]) queue

private def searchLoop (nodes : Array GraphNode) (root : Nat) (queue : Array Nat)
    (cursor : Nat) (visited queued : Std.HashSet Nat) : Nat → Bool
  | 0 => false
  | fuel + 1 =>
    if cursor >= queue.size then false
    else
      let current := queue.getD cursor 0
      if visited.contains current then
        searchLoop nodes root queue (cursor + 1) visited queued fuel
      else
        let nextVisited := visited.insert current
        match nodes[current]? with
        | none => searchLoop nodes root queue (cursor + 1) nextVisited queued fuel
        | some node =>
          if current != root &&
             (node.fqName == "android.os.Parcelable" || node.simpleName == "Parcelable") then
            true
          else
            let (nextQueue, nextQueued) := Id.run do
              let mut nextQueue := queue
              let mut nextQueued := queued
              for edge in node.edges do
                if !nextQueued.contains edge && !nextVisited.contains edge then
                  nextQueued := nextQueued.insert edge
                  nextQueue := nextQueue.push edge
              return (nextQueue, nextQueued)
            searchLoop nodes root nextQueue (cursor + 1) nextVisited nextQueued fuel

def searchParcelable (nodes : List GraphNode) (root : Nat) (queue visited : List Nat) : Nat → Bool :=
  searchLoop nodes.toArray root queue.toArray 0 (Std.HashSet.ofList visited) (Std.HashSet.ofList queue)

def reachableParcelable (nodes : List GraphNode) : Bool :=
  searchParcelable nodes 0 [0] [] (nodes.length + 1)

def decide (isClass isInner : Bool) (originBits : Nat) (nodes : List GraphNode) : Nat :=
  if originBits != 0 then 0
  else if !isClass then actionUnsupportedKind
  else if isInner then actionInnerClass
  else if reachableParcelable nodes then actionSynthesize
  else actionMissingParcelable

def node (fq simple : String) (edges : List Nat) : GraphNode := ⟨fq, simple, edges⟩

theorem direct_indirect_simple_and_unreachable_graphs_instance :
    reachableParcelable [node "com.example.User" "User" [1], node "android.os.Parcelable" "Parcelable" []] ∧
    reachableParcelable [node "com.example.User" "User" [1], node "com.example.Base" "Base" [2], node "android.os.Parcelable" "Parcelable" []] ∧
    reachableParcelable [node "com.example.User" "User" [1], node "other.Parcelable" "Parcelable" []] ∧
    !reachableParcelable [node "com.example.User" "User" [], node "android.os.Parcelable" "Parcelable" []] := by native_decide

theorem cyclic_graph_stops_and_excludes_self_instance :
    !reachableParcelable [node "com.example.Parcelable" "Parcelable" [0]] ∧
    reachableParcelable [node "com.example.User" "User" [1], node "com.example.Base" "Base" [0, 2], node "android.os.Parcelable" "Parcelable" []] := by native_decide

theorem diagnostic_priority_instance :
    decide false false 0 [] = actionUnsupportedKind ∧
    decide false true 0 [] = actionUnsupportedKind ∧
    decide true true 0 [] = actionInnerClass ∧
    decide true false 1 [] = 0 := by native_decide

end ParserProofs.ParcelizeEligibility
