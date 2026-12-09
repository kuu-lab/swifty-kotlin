import Std.Data.HashMap
import Std.Data.HashSet

namespace ParserProofs.MavenDependencyTraversal

structure Request where
  version : UInt64
  strict : Bool := false
  deriving Inhabited

structure Edge where
  moduleID : UInt64
  request : Request

structure Descriptor where
  constraints : Array Edge
  dependencies : Array Edge

structure Traversal where
  excluded : Std.HashSet UInt64
  order : Array UInt64 := #[]
  requests : Std.HashMap UInt64 (List Request) := {}
  pendingConstraints : Std.HashMap UInt64 (List Request) := {}

def request (state : Traversal) (edge : Edge) : Traversal :=
  if state.excluded.contains edge.moduleID then state
  else
    match state.requests[edge.moduleID]? with
    | some requests =>
      { state with requests := state.requests.insert edge.moduleID (edge.request :: requests) }
    | none =>
      let pending := state.pendingConstraints[edge.moduleID]?.getD []
      { state with
        order := state.order.push edge.moduleID
        requests := state.requests.insert edge.moduleID (pending ++ [edge.request])
        pendingConstraints := state.pendingConstraints.erase edge.moduleID }

def constrain (state : Traversal) (edge : Edge) : Traversal :=
  let constraint := { edge.request with strict := false }
  match state.requests[edge.moduleID]? with
  | some requests =>
    { state with requests := state.requests.insert edge.moduleID (constraint :: requests) }
  | none =>
    let pending := state.pendingConstraints[edge.moduleID]?.getD []
    { state with pendingConstraints := state.pendingConstraints.insert edge.moduleID (constraint :: pending) }

def requestsFor (state : Traversal) (moduleID : UInt64) : List Request :=
  (state.requests[moduleID]?.getD []).reverse

def applyDescriptor (state : Traversal) (result : Option Descriptor) : Traversal :=
  match result with
  | none => state
  | some descriptor =>
    descriptor.dependencies.foldl request (descriptor.constraints.foldl constrain state)

def traverse (excluded : Std.HashSet UInt64) (roots : Array Edge)
    (load : UInt64 → List Request → IO (Option Descriptor)) : IO Traversal := do
  let mut state := roots.foldl request { excluded }
  let mut index := 0
  while index < state.order.size do
    let moduleID := state.order[index]!
    index := index + 1
    let result ← load moduleID (requestsFor state moduleID)
    state := applyDescriptor state result
  return state

theorem excluded_request (state : Traversal) (edge : Edge)
    (excluded : state.excluded.contains edge.moduleID = true) :
    request state edge = state := by
  simp [request, excluded]

theorem known_request_keeps_order (state : Traversal) (edge : Edge) (requests : List Request)
    (known : state.requests[edge.moduleID]? = some requests) :
    (request state edge).order = state.order := by
  by_cases excluded : state.excluded.contains edge.moduleID = true <;>
    simp [request, excluded, known]

theorem constraint_keeps_order (state : Traversal) (edge : Edge) :
    (constrain state edge).order = state.order := by
  unfold constrain
  split <;> rfl

end ParserProofs.MavenDependencyTraversal
