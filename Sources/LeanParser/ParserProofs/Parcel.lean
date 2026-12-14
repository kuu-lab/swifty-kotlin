import Std.Data.HashSet

set_option warningAsError true

namespace ParserProofs.ParcelMethodSelection

def writeString := 1
def writeInt := 2
def writeLong := 3
def writeFloat := 4
def writeDouble := 5
def writeParcelable := 6
def writeValue := 7
def readString := 8
def readInt := 9
def readLong := 10
def readFloat := 11
def readDouble := 12
def readParcelable := 13

def typeString := 1
def typeInt := 2
def typeChar := 3
def typeShort := 4
def typeBoolean := 5
def typeLong := 6
def typeFloat := 7
def typeDouble := 8
def typeOther := 9

def available (bits method : Nat) : Bool := (bits / (2 ^ method)) % 2 == 1

def chooseWrite (typeTag bits : Nat) : Nat :=
  let preferred :=
    if typeTag == typeString then writeString
    else if typeTag == typeInt || typeTag == typeChar || typeTag == typeShort || typeTag == typeBoolean then writeInt
    else if typeTag == typeLong then writeLong
    else if typeTag == typeFloat then writeFloat
    else if typeTag == typeDouble then writeDouble
    else 0
  if preferred != 0 then
    if available bits preferred then preferred else 0
  else if available bits writeParcelable then writeParcelable
  else if available bits writeValue then writeValue
  else 0

def chooseRead (typeTag bits : Nat) : Nat :=
  let preferred :=
    if typeTag == typeString then readString
    else if typeTag == typeInt || typeTag == typeChar || typeTag == typeShort || typeTag == typeBoolean then readInt
    else if typeTag == typeLong then readLong
    else if typeTag == typeFloat then readFloat
    else if typeTag == typeDouble then readDouble
    else 0
  if preferred != 0 then
    if available bits preferred then preferred else 0
  else if available bits readParcelable then readParcelable
  else 0

def choose (typeTag isRead bits : Nat) : Nat :=
  if isRead == 1 then chooseRead typeTag bits else chooseWrite typeTag bits

theorem primitive_and_string_routes_instance :
    choose typeInt 0 (2^writeInt) = writeInt ∧
    choose typeChar 0 (2^writeInt) = writeInt ∧
    choose typeShort 0 (2^writeInt) = writeInt ∧
    choose typeBoolean 0 (2^writeInt) = writeInt ∧
    choose typeString 0 (2^writeString) = writeString ∧
    choose typeLong 0 (2^writeLong) = writeLong ∧
    choose typeFloat 0 (2^writeFloat) = writeFloat ∧
    choose typeDouble 0 (2^writeDouble) = writeDouble := by decide

theorem parcelable_priority_and_missing_candidates_instance :
    choose typeOther 0 (2^writeParcelable + 2^writeValue) = writeParcelable ∧
    choose typeOther 0 (2^writeValue) = writeValue ∧
    choose typeOther 0 0 = 0 ∧
    choose typeInt 0 0 = 0 := by decide

theorem read_routes_instance :
    choose typeBoolean 1 (2^readInt) = readInt ∧
    choose typeString 1 (2^readString) = readString ∧
    choose typeOther 1 (2^readParcelable) = readParcelable ∧
    choose typeOther 1 0 = 0 := by decide

end ParserProofs.ParcelMethodSelection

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
    !reachableParcelable [node "com.example.User" "User" [], node "android.os.Parcelable" "Parcelable" []] := by
  simp [reachableParcelable, searchParcelable, searchLoop, node]

theorem cyclic_graph_stops_and_excludes_self_instance :
    !reachableParcelable [node "com.example.Parcelable" "Parcelable" [0]] ∧
    reachableParcelable [node "com.example.User" "User" [1], node "com.example.Base" "Base" [0, 2], node "android.os.Parcelable" "Parcelable" []] := by
  simp [reachableParcelable, searchParcelable, searchLoop, node]

theorem diagnostic_priority_instance :
    decide false false 0 [] = actionUnsupportedKind ∧
    decide false true 0 [] = actionUnsupportedKind ∧
    decide true true 0 [] = actionInnerClass ∧
    decide true false 1 [] = 0 := by decide

end ParserProofs.ParcelizeEligibility
