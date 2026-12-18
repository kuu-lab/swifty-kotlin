import Std.Data.HashSet.Basic

namespace ParserProofs.ReifiedTypeTokenCapture

inductive TypeShape where
  | other
  | typeParameter
  | classType
  | functionType
  | kClassType
  | intersection
  deriving DecidableEq

inductive EdgeShape where
  | invariant
  | out
  | in
  | star
  | contextReceiver
  | receiver
  | parameter
  | result
  | kClassArgument
  | intersectionMember
  deriving DecidableEq

structure TypeEdge where
  shape : EdgeShape
  target : Option Nat
  deriving DecidableEq

structure TypeNode where
  shape : TypeShape
  symbol : UInt32
  reified : Bool
  edges : Array TypeEdge
  deriving DecidableEq

private structure WalkState where
  visited : Std.HashSet Nat
  seenSymbols : Std.HashSet UInt32
  reversedSymbols : List UInt32

private def traversedChildren (node : TypeNode) : List Nat :=
  let targets := node.edges.toList.filterMap fun edge => edge.target
  match node.shape with
  | .other | .typeParameter => []
  | .classType =>
    node.edges.toList.filterMap fun edge =>
      match edge.shape, edge.target with
      | .invariant, some target
      | .out, some target
      | .in, some target => some target
      | _, _ => none
  | .functionType => targets
  | .kClassType => targets
  | .intersection => targets

private def visit (nodes : Array TypeNode) : List Nat → WalkState → Nat → WalkState
  | _, state, 0 => state
  | [], state, _ + 1 => state
  | index :: pending, state, fuel + 1 =>
    if state.visited.contains index then
      visit nodes pending state fuel
    else
      match nodes[index]? with
      | none => visit nodes pending state fuel
      | some node =>
        let visited := state.visited.insert index
        let (seenSymbols, reversedSymbols) :=
          match node.shape with
          | .typeParameter =>
            if node.reified && !state.seenSymbols.contains node.symbol then
              (state.seenSymbols.insert node.symbol, node.symbol :: state.reversedSymbols)
            else
              (state.seenSymbols, state.reversedSymbols)
          | _ => (state.seenSymbols, state.reversedSymbols)
        let nextState : WalkState := { visited, seenSymbols, reversedSymbols }
        visit nodes (traversedChildren node ++ pending) nextState fuel

def collect (nodes : Array TypeNode) (roots : List Nat) : Array UInt32 :=
  let fuel := roots.length + nodes.foldl (fun total node => total + node.edges.size) 0
  let initial : WalkState := { visited := {}, seenSymbols := {}, reversedSymbols := [] }
  (visit nodes roots initial fuel).reversedSymbols.reverse.toArray

example :
    collect #[
      { shape := .functionType, symbol := 0, reified := false, edges := #[
        ⟨.contextReceiver, some 1⟩,
        ⟨.receiver, some 2⟩,
        ⟨.parameter, some 3⟩,
        ⟨.result, some 4⟩
      ] },
      { shape := .typeParameter, symbol := 41, reified := true, edges := #[] },
      { shape := .intersection, symbol := 0, reified := false, edges := #[
        ⟨.intersectionMember, some 5⟩,
        ⟨.intersectionMember, some 1⟩
      ] },
      { shape := .classType, symbol := 0, reified := false, edges := #[
        ⟨.out, some 6⟩,
        ⟨.star, none⟩,
        ⟨.in, some 7⟩,
        ⟨.invariant, some 6⟩
      ] },
      { shape := .kClassType, symbol := 0, reified := false, edges := #[
        ⟨.kClassArgument, some 8⟩
      ] },
      { shape := .typeParameter, symbol := 42, reified := true, edges := #[] },
      { shape := .typeParameter, symbol := 41, reified := true, edges := #[] },
      { shape := .typeParameter, symbol := 43, reified := true, edges := #[] },
      { shape := .typeParameter, symbol := 42, reified := true, edges := #[] }
    ] [0, 1] = #[41, 42, 43] := by native_decide

end ParserProofs.ReifiedTypeTokenCapture
