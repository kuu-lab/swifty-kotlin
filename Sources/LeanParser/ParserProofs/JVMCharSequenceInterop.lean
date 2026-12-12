namespace ParserProofs.JVMCharSequenceInterop

structure SupertypeNode where
  isCharSequence : Bool
  parents : Array Nat

def inheritsCharSequence (graph : Array SupertypeNode) : Bool := Id.run do
  let mut pending := #[0]
  let mut visited := (Array.replicate graph.size false).setIfInBounds 0 true
  for index in [:graph.size] do
    let some node := pending[index]? >>= (fun id => graph[id]?) | break
    for parent in node.parents do
      if (graph[parent]?.map (·.isCharSequence)).getD false then return true
      if visited[parent]? == some false then
        visited := visited.setIfInBounds parent true
        pending := pending.push parent
  return false

inductive ResultKind where
  | other | int | char
  deriving BEq

structure Candidate where
  nameMatches : Bool
  parameterCount : Nat
  firstParameterIsInt : Bool
  result : ResultKind
  isAbstract : Bool
  signature : Nat

def matchesGet (candidate : Candidate) : Bool :=
  candidate.nameMatches && candidate.parameterCount == 1 &&
    candidate.firstParameterIsInt && candidate.result == .char

def matchesLength (candidate : Candidate) : Bool :=
  candidate.nameMatches && candidate.parameterCount == 0 && candidate.result == .int

def select (eligible : Candidate → Bool) (isInterface : Bool) (occupied : Nat → Bool)
    (candidates : List Candidate) : Option Nat := do
  let index ← candidates.findIdx? eligible
  let target ← candidates[index]?
  if (isInterface && target.isAbstract) || occupied target.signature then none else some index

structure Plan where
  charAt : Option Nat := none
  length : Option Nat := none
  deriving DecidableEq

def plan (graph : Array SupertypeNode) (isInterface : Bool) (occupied : Nat → Bool)
    (methods properties : List Candidate) : Plan :=
  if inheritsCharSequence graph then
    ⟨select matchesGet isInterface occupied methods, select matchesLength isInterface occupied properties⟩
  else {}

theorem plan_without_inheritance (graph : Array SupertypeNode) (isInterface : Bool)
    (occupied : Nat → Bool) (methods properties : List Candidate)
    (unrelated : inheritsCharSequence graph = false) :
    plan graph isInterface occupied methods properties = {} := by
  simp [plan, unrelated]

theorem select_first_match (eligible : Candidate → Bool) (isInterface : Bool) (occupied : Nat → Bool)
    (first : Candidate) (rest : List Candidate) (matched : eligible first = true) :
    select eligible isInterface occupied (first :: rest) =
      (if (isInterface && first.isAbstract) || occupied first.signature then none else some 0) := by
  simp [select, List.findIdx?_cons, matched]

theorem select_abstract_interface (eligible : Candidate → Bool) (occupied : Nat → Bool)
    (first : Candidate) (rest : List Candidate) (matched : eligible first = true)
    (abstractTarget : first.isAbstract = true) :
    select eligible true occupied (first :: rest) = none := by
  rw [select_first_match _ _ _ _ _ matched]
  simp [abstractTarget]

theorem select_occupied (eligible : Candidate → Bool) (isInterface : Bool) (occupied : Nat → Bool)
    (first : Candidate) (rest : List Candidate) (matched : eligible first = true)
    (duplicate : occupied first.signature = true) :
    select eligible isInterface occupied (first :: rest) = none := by
  rw [select_first_match _ _ _ _ _ matched]
  simp [duplicate]

end ParserProofs.JVMCharSequenceInterop
