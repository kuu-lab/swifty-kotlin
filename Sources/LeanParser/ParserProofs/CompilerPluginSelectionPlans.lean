import Std.Data.HashSet.Lemmas

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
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

theorem available_zero (method : Nat) : available 0 method = false := by
  simp [available]

theorem primitive_and_string_write_routes (bits : Nat) :
    choose typeString 0 bits = (if available bits writeString then writeString else 0) ∧
    (∀ tag, (tag = typeInt ∨ tag = typeChar ∨ tag = typeShort ∨ tag = typeBoolean) →
      choose tag 0 bits = (if available bits writeInt then writeInt else 0)) ∧
    choose typeLong 0 bits = (if available bits writeLong then writeLong else 0) ∧
    choose typeFloat 0 bits = (if available bits writeFloat then writeFloat else 0) ∧
    choose typeDouble 0 bits = (if available bits writeDouble then writeDouble else 0) := by
  refine ⟨?_, ?_, ?_, ?_, ?_⟩
  · simp [choose, chooseWrite, typeString, writeString]; rfl
  · intro tag hTag
    rcases hTag with rfl | rfl | rfl | rfl <;>
      (simp [choose, chooseWrite, typeString, typeInt, typeChar, typeShort, typeBoolean, writeInt]; rfl)
  · simp [choose, chooseWrite, typeString, typeInt, typeChar, typeShort, typeBoolean, typeLong, writeLong]; rfl
  · simp [choose, chooseWrite, typeString, typeInt, typeChar, typeShort, typeBoolean, typeLong, typeFloat, writeFloat]; rfl
  · simp [choose, chooseWrite, typeString, typeInt, typeChar, typeShort, typeBoolean, typeLong, typeFloat, typeDouble, writeDouble]; rfl

theorem parcelable_priority_over_writeValue (bits : Nat)
    (hParcelable : available bits writeParcelable = true) :
    choose typeOther 0 bits = writeParcelable := by
  simp [choose, chooseWrite, typeOther, typeString, typeInt, typeChar, typeShort,
    typeBoolean, typeLong, typeFloat, typeDouble, hParcelable]

theorem writeValue_fallback_when_parcelable_missing (bits : Nat)
    (hNoParcelable : available bits writeParcelable = false)
    (hValue : available bits writeValue = true) :
    choose typeOther 0 bits = writeValue := by
  simp [choose, chooseWrite, typeOther, typeString, typeInt, typeChar, typeShort,
    typeBoolean, typeLong, typeFloat, typeDouble, hNoParcelable, hValue]

theorem missing_candidates_return_zero (typeTag isRead : Nat) :
    choose typeTag isRead 0 = 0 := by
  unfold choose
  split
  · unfold chooseRead
    split <;> simp [available_zero]
  · unfold chooseWrite
    split <;> simp [available_zero]

theorem read_routes (bits : Nat) :
    choose typeString 1 bits = (if available bits readString then readString else 0) ∧
    (∀ tag, (tag = typeInt ∨ tag = typeChar ∨ tag = typeShort ∨ tag = typeBoolean) →
      choose tag 1 bits = (if available bits readInt then readInt else 0)) ∧
    choose typeLong 1 bits = (if available bits readLong then readLong else 0) ∧
    choose typeFloat 1 bits = (if available bits readFloat then readFloat else 0) ∧
    choose typeDouble 1 bits = (if available bits readDouble then readDouble else 0) ∧
    choose typeOther 1 bits = (if available bits readParcelable then readParcelable else 0) := by
  refine ⟨?_, ?_, ?_, ?_, ?_, ?_⟩
  · simp [choose, chooseRead, typeString, readString]; rfl
  · intro tag hTag
    rcases hTag with rfl | rfl | rfl | rfl <;>
      (simp [choose, chooseRead, typeString, typeInt, typeChar, typeShort, typeBoolean, readInt]; rfl)
  · simp [choose, chooseRead, typeString, typeInt, typeChar, typeShort, typeBoolean, typeLong, readLong]; rfl
  · simp [choose, chooseRead, typeString, typeInt, typeChar, typeShort, typeBoolean, typeLong, typeFloat, readFloat]; rfl
  · simp [choose, chooseRead, typeString, typeInt, typeChar, typeShort, typeBoolean, typeLong, typeFloat, typeDouble, readDouble]; rfl
  · simp [choose, chooseRead, typeOther, typeString, typeInt, typeChar, typeShort, typeBoolean, typeLong, typeFloat, typeDouble]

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

private def enqueueNewFastGo (edges : List Nat) (seen : Std.HashSet Nat)
    (addedRev : List Nat) : List Nat :=
  match edges with
  | [] => addedRev.reverse
  | edge :: rest =>
    if seen.contains edge then
      enqueueNewFastGo rest seen addedRev
    else
      enqueueNewFastGo rest (seen.insert edge) (edge :: addedRev)

private def enqueueNewFast (edges queue visited : List Nat) : List Nat :=
  let seen := Std.HashSet.ofList (queue ++ visited)
  queue ++ enqueueNewFastGo edges seen []

private theorem enqueueNewFastGo_eq (edges base visited : List Nat)
    (seen : Std.HashSet Nat) (addedRev : List Nat)
    (hseen : ∀ k, seen.contains k = ((base ++ addedRev.reverse).contains k || visited.contains k)) :
    base ++ enqueueNewFastGo edges seen addedRev =
      edges.foldl (fun cur edge =>
        if cur.contains edge || visited.contains edge then cur else cur ++ [edge])
        (base ++ addedRev.reverse) := by
  induction edges generalizing seen addedRev with
  | nil => simp [enqueueNewFastGo]
  | cons edge rest ih =>
    rw [enqueueNewFastGo, List.foldl_cons, hseen edge]
    cases h : ((base ++ addedRev.reverse).contains edge || visited.contains edge)
    · simp only [Bool.false_eq_true, ↓reduceIte]
      have h' := ih (seen.insert edge) (edge :: addedRev) (by
        intro k
        simp only [Std.HashSet.contains_insert, hseen k, List.reverse_cons, ← List.append_assoc]
        by_cases hk : edge = k
        · subst hk; simp
        · simp [hk, Ne.symm hk])
      simpa [List.reverse_cons, List.append_assoc] using h'
    · simp only [↓reduceIte]
      exact ih seen addedRev hseen

@[csimp] private theorem enqueueNew_eq_fast : @enqueueNew = @enqueueNewFast := by
  funext edges queue visited
  symm
  simp only [enqueueNewFast, enqueueNew]
  have h := enqueueNewFastGo_eq edges queue visited (Std.HashSet.ofList (queue ++ visited)) [] (by
    intro k
    simp)
  simpa using h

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

theorem reachableParcelable_nil : reachableParcelable [] = false := by
  unfold reachableParcelable searchParcelable
  simp [searchLoop]

theorem reachableParcelable_root_without_edges (fq simple : String) (rest : List GraphNode) :
    reachableParcelable (node fq simple [] :: rest) = false := by
  unfold reachableParcelable searchParcelable
  simp [searchLoop, node]

theorem reachableParcelable_self_loop_excludes_self (fq simple : String) :
    reachableParcelable [node fq simple [0]] = false := by
  unfold reachableParcelable searchParcelable
  simp [searchLoop, node]

theorem reachableParcelable_direct_edge (fq0 s0 fq1 s1 : String) (e1 : List Nat)
    (hMatch : fq1 = "android.os.Parcelable" ∨ s1 = "Parcelable") :
    reachableParcelable [node fq0 s0 [1], node fq1 s1 e1] = true := by
  unfold reachableParcelable searchParcelable
  rcases hMatch with rfl | rfl <;> simp [searchLoop, node]

theorem diagnostic_priority_nonzero_origin
    (isClass isInner : Bool) (originBits : Nat) (nodes : List GraphNode)
    (hOrigin : originBits ≠ 0) :
    decide isClass isInner originBits nodes = 0 := by
  simp [decide, hOrigin]

theorem diagnostic_priority_non_class (isInner : Bool) (nodes : List GraphNode) :
    decide false isInner 0 nodes = actionUnsupportedKind := by
  simp [decide]

theorem diagnostic_priority_inner_class (nodes : List GraphNode) :
    decide true true 0 nodes = actionInnerClass := by
  simp [decide]

theorem diagnostic_priority_regular_class (nodes : List GraphNode) :
    decide true false 0 nodes =
      if reachableParcelable nodes then actionSynthesize else actionMissingParcelable := by
  simp [decide]

end ParserProofs.ParcelizeEligibility
end

section
namespace ParserProofs.SamWithReceiverSelection

structure Candidate where
  isInterface : Bool
  isFunInterface : Bool
  isSynthetic : Bool
  isPrecomputedStdlibSynthetic : Bool
  annotations : List String

def eligibleShape (candidate : Candidate) : Bool :=
  candidate.isInterface && candidate.isFunInterface &&
  !candidate.isSynthetic && !candidate.isPrecomputedStdlibSynthetic

def eligible (triggers : List String) (candidate : Candidate) : Bool :=
  eligibleShape candidate &&
  candidate.annotations.any fun annotation => triggers.contains annotation

private def selectWhere (predicate : Candidate → Bool) (candidates : List Candidate) : List Nat :=
  candidates.zipIdx.filterMap fun (candidate, index) =>
    if predicate candidate then some index else none

def selectShapes (candidates : List Candidate) : List Nat :=
  selectWhere eligibleShape candidates

def select (triggers : List String) (candidates : List Candidate) : List Nat :=
  selectWhere (eligible triggers) candidates

private def selectFast (triggers : List String) (candidates : List Candidate) : List Nat :=
  let triggerSet := Std.HashSet.ofList triggers
  selectWhere (fun candidate =>
    eligibleShape candidate && candidate.annotations.any triggerSet.contains) candidates

@[csimp] private theorem select_eq_fast : @select = @selectFast := by
  funext triggers candidates
  simp only [select, selectFast, selectWhere]
  congr 1
  funext pair
  have hany :
      pair.1.annotations.any (Std.HashSet.ofList triggers).contains =
        pair.1.annotations.any (fun annotation => triggers.contains annotation) := by
    apply List.any_congr rfl
    intro annotation
    simp
  simp [eligible, hany]

theorem mem_select_iff {triggers : List String} {candidates : List Candidate} {index : Nat} :
    index ∈ select triggers candidates ↔
      ∃ candidate, (candidate, index) ∈ candidates.zipIdx ∧
        candidate.isInterface = true ∧ candidate.isFunInterface = true ∧
        candidate.isSynthetic = false ∧ candidate.isPrecomputedStdlibSynthetic = false ∧
        ∃ annotation, annotation ∈ candidate.annotations ∧ annotation ∈ triggers := by
  simp [select, selectWhere, List.mem_filterMap, eligible, eligibleShape, Bool.and_eq_true, List.any_eq_true, and_assoc]
  constructor
  · intro selected
    obtain ⟨candidate, position, facts⟩ := selected
    obtain ⟨member, isInterface, isFunInterface, isSynthetic, isPrecomputed, annotation, sameIndex⟩ := facts
    cases sameIndex
    exact ⟨candidate, member, isInterface, isFunInterface, isSynthetic, isPrecomputed, annotation⟩
  · intro selected
    obtain ⟨candidate, member, isInterface, isFunInterface, isSynthetic, isPrecomputed, annotation⟩ := selected
    exact ⟨candidate, index, member, isInterface, isFunInterface, isSynthetic, isPrecomputed,
      annotation, rfl⟩

end ParserProofs.SamWithReceiverSelection
end
