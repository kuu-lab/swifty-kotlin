import Std.Data.HashMap
import Std.Data.HashSet

set_option warningAsError true

namespace ParserProofs.KClassAncestorRegistration

/-- Runtime type-token bases use the low byte. Only nominal tokens may be
expanded through a direct supertype edge. -/
def nominalBase : UInt64 := 6
def baseMask : UInt64 := 0xff

def isNominalToken (token : UInt64) : Bool :=
  (token &&& baseMask) == nominalBase

structure Edge where
  symbol : Nat
  token : UInt64
  deriving Repr, DecidableEq

structure ClassNode where
  symbol : Nat
  valid : Bool
  isSealed : Bool
  directSupertypes : List Edge
  sealedSubclasses : List Edge
  deriving Repr, DecidableEq

inductive RootMode where
  | fullVisit
  | transitiveOnly
  deriving Repr, DecidableEq

/-- The event stream is a traversal script. `enter`/`exit` delimit the same
recursive activation that the former Swift lowering used, so a sealed-edge
registration can use the parent and child activation tokens in the original
side-effect order. -/
inductive Event where
  | enter (symbol : Nat)
  | exit
  | token (symbol : Nat)
  | preMetadata (symbol : Nat)
  | postMetadata (symbol : Nat)
  | sealedEdge (parent child : Nat)
  deriving Repr, DecidableEq

inductive Task where
  | visit (symbol : Nat)
  | superEdges (owner : Nat) (edges : List Edge)
  | sealedEdges (owner : Nat) (edges : List Edge)
  | registerSealedEdge (parent child : Nat)
  | finish (symbol : Nat)
  deriving Repr, DecidableEq

structure MachineState where
  visited : List Nat
  stack : List Task
  eventsRev : List Event
  deriving Repr, DecidableEq

inductive MachineOutcome where
  | complete (events : List Event) (visited : List Nat)
  | needsSymbol (symbol : Nat)
  | fuelExhausted
  deriving Repr, DecidableEq

def emit (event : Event) (state : MachineState) : MachineState :=
  { state with eventsRev := event :: state.eventsRev }

def findNode (nodes : List ClassNode) (symbol : Nat) : Option ClassNode :=
  nodes.find? (·.symbol == symbol)

private def nodeMapOf (nodes : List ClassNode) : Std.HashMap Nat ClassNode :=
  nodes.foldl (fun map node =>
    match map[node.symbol]? with
    | some _ => map
    | none => map.insert node.symbol node) {}

def run (nodes : Std.HashMap Nat ClassNode) : Nat → MachineState → Std.HashSet Nat → MachineOutcome
    | 0, _, _ => .fuelExhausted
    | fuel + 1, state, visitedSet =>
      match state.stack with
      | [] => .complete state.eventsRev.reverse state.visited
      | task :: rest =>
        match task with
        | .visit symbol =>
          let entered := emit (.enter symbol) { state with stack := rest }
          if visitedSet.contains symbol then
            run nodes fuel (emit .exit entered) visitedSet
          else
            match nodes[symbol]? with
            | none => .needsSymbol symbol
            | some node =>
              if !node.valid then
                run nodes fuel (emit .exit entered) visitedSet
              else
                let expanded := emit (.preMetadata symbol)
                  { entered with visited := symbol :: entered.visited }
                let withoutSealed := (Task.finish symbol) :: rest
                let withSealed :=
                  if node.isSealed then
                    (Task.sealedEdges symbol node.sealedSubclasses) :: withoutSealed
                  else
                    withoutSealed
                let stack := (Task.superEdges symbol node.directSupertypes) :: withSealed
                run nodes fuel { expanded with stack := stack } (visitedSet.insert symbol)
        | .superEdges owner edges =>
          match edges with
          | [] => run nodes fuel { state with stack := rest } visitedSet
          | edge :: remaining =>
            if visitedSet.contains edge.symbol || !isNominalToken edge.token then
              run nodes fuel { state with stack := (Task.superEdges owner remaining) :: rest } visitedSet
            else
              let prepared := emit (.token edge.symbol) state
              run nodes fuel
                { prepared with stack :=
                    (Task.visit edge.symbol) :: (Task.superEdges owner remaining) :: rest } visitedSet
        | .sealedEdges owner edges =>
          match edges with
          | [] => run nodes fuel { state with stack := rest } visitedSet
          | edge :: remaining =>
            let prepared := emit (.token edge.symbol) state
            run nodes fuel
              { prepared with stack :=
                  (Task.visit edge.symbol) :: (Task.registerSealedEdge owner edge.symbol) ::
                    (Task.sealedEdges owner remaining) :: rest } visitedSet
        | .registerSealedEdge parent child =>
          run nodes fuel (emit (.sealedEdge parent child) { state with stack := rest }) visitedSet
        | .finish symbol =>
          let finished := emit .exit (emit (.postMetadata symbol) { state with stack := rest })
          run nodes fuel finished visitedSet

def edgeCount (nodes : List ClassNode) : Nat :=
  nodes.foldl (fun total node =>
    total + node.directSupertypes.length + node.sealedSubclasses.length) 0

/-- A conservative step budget. Every expanded node is marked before its
children are scheduled, so valid nodes expand at most once; non-expanding
visits are still bounded by the finite edge occurrences that created them. -/
def stepBudget (nodes : List ClassNode) : Nat :=
  8 + 8 * nodes.length + 8 * edgeCount nodes

def plan (nodes : List ClassNode) (mode : RootMode) (root : Nat)
    (initialVisited : List Nat) : MachineOutcome :=
  let nodeMap := nodeMapOf nodes
  let visitedSet := Std.HashSet.ofList initialVisited
  match mode with
  | .fullVisit =>
    run nodeMap (stepBudget nodes)
      ⟨initialVisited, [Task.visit root], []⟩ visitedSet
  | .transitiveOnly =>
    match nodeMap[root]? with
    | none => .needsSymbol root
    | some node =>
      run nodeMap (stepBudget nodes)
        ⟨initialVisited, [Task.superEdges root node.directSupertypes], []⟩ visitedSet

private def nominal : UInt64 := 6
private def nonNominal : UInt64 := 3

private def edge (symbol : Nat) (token : UInt64 := nominal) : Edge :=
  ⟨symbol, token⟩

private def node (symbol : Nat) (supers : List Edge := []) (sealeds : List Edge := [])
    (valid : Bool := true) (isSealed : Bool := false) : ClassNode :=
  ⟨symbol, valid, isSealed, supers, sealeds⟩

private def diamondNodes : List ClassNode :=
  [node 1 [edge 2, edge 3], node 2 [edge 4], node 3 [edge 4], node 4]

/-- Diamond ancestry is depth-first in declared edge order. The shared base is
expanded only through the first branch; the second branch contributes no
duplicate metadata activation. -/
theorem diamond_registration_is_ordered_and_deduplicated :
    plan diamondNodes .fullVisit 1 [] =
      .complete [
        .enter 1, .preMetadata 1,
        .token 2, .enter 2, .preMetadata 2,
        .token 4, .enter 4, .preMetadata 4, .postMetadata 4, .exit,
        .postMetadata 2, .exit,
        .token 3, .enter 3, .preMetadata 3,
        .postMetadata 3, .exit,
        .postMetadata 1, .exit
      ] [3, 4, 2, 1] := by
  native_decide

private def cyclicNodes : List ClassNode :=
  [node 10 [edge 20], node 20 [] [edge 10] true true]

/-- A construction-seeded root still traverses its ancestors. When the sealed
ancestor points back to that root, the child activation is a no-op but the
sealed subclass registration is retained in its original position. -/
theorem seeded_cycle_preserves_sealed_edge_order :
    plan cyclicNodes .transitiveOnly 10 [10] =
      .complete [
        .token 20, .enter 20, .preMetadata 20,
        .token 10, .enter 10, .exit,
        .sealedEdge 20 10,
        .postMetadata 20, .exit
      ] [20, 10] := by
  native_decide

/-- Token eligibility is part of traversal, not a Swift prefilter: a
non-nominal direct supertype is skipped even when it has not been visited. -/
theorem non_nominal_supertype_is_not_expanded :
    plan [node 1 [edge 2 nonNominal, edge 3], node 2, node 3] .fullVisit 1 [] =
      .complete [
        .enter 1, .preMetadata 1,
        .token 3, .enter 3, .preMetadata 3, .postMetadata 3, .exit,
        .postMetadata 1, .exit
      ] [3, 1] := by
  native_decide

/-- Metadata activation is deduplicated, but duplicate sealed edge entries in
the source graph remain duplicate edge registrations, matching the legacy
lowering's side effects. -/
theorem duplicate_sealed_edges_keep_edge_effects_without_duplicate_metadata :
    plan [node 1 [] [edge 2, edge 2] true true, node 2] .fullVisit 1 [] =
      .complete [
        .enter 1, .preMetadata 1,
        .token 2, .enter 2, .preMetadata 2, .postMetadata 2, .exit,
        .sealedEdge 1 2,
        .token 2, .enter 2, .exit,
        .sealedEdge 1 2,
        .postMetadata 1, .exit
      ] [2, 1] := by
  native_decide


/-- The typed bridge is incremental: traversal stops at the first nominal
edge whose target node is absent and asks Swift to materialize exactly that
symbol, rather than requiring a Swift-side transitive prewalk. -/
theorem missing_nominal_supertype_requests_only_that_symbol :
    plan [node 1 [edge 2]] .fullVisit 1 [] = .needsSymbol 2 := by
  native_decide

/-- An initially visited edge is ignored before token emission, matching the
legacy `where !visited` filter even when its node is present. -/
theorem initially_visited_supertype_emits_no_token :
    plan [node 1 [edge 2], node 2] .fullVisit 1 [2] =
      .complete [.enter 1, .preMetadata 1, .postMetadata 1, .exit] [1, 2] := by
  native_decide

end ParserProofs.KClassAncestorRegistration
