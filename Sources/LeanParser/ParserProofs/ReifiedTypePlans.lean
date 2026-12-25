import Std.Data.HashSet.Basic

/- Original module: ReifiedCallArguments. -/

namespace ParserProofs.ReifiedCallArguments

structure Intersection where
  partCount : Nat
  anyCount : Nat
  uncapturedParameterCount : Nat

structure Argument where
  containsCapture : Bool
  intersection : Option Intersection

structure Parameter where
  isReified : Bool
  argument : Option Argument

inductive Diagnostic where
  | capture
  | intersection
  deriving DecidableEq

def diagnose (isKotlinArrayOf : Bool) (index : Nat) (parameter : Parameter) : Option Diagnostic := do
  if !(parameter.isReified || (isKotlinArrayOf && index == 0)) then
    none
  else
    let argument ← parameter.argument
    if argument.containsCapture then
      some .capture
    else
      let parts ← argument.intersection
      if parts.partCount == 2 && parts.anyCount == 1 && parts.uncapturedParameterCount == 1 then
        none
      else
        some .intersection

def plan (isKotlinArrayOf : Bool) (parameters : List Parameter) : List (Option Diagnostic) :=
  parameters.zipIdx.map fun (parameter, index) => diagnose isKotlinArrayOf index parameter

theorem capture_first (isKotlinArrayOf : Bool) (index : Nat) (parts : Option Intersection) :
    diagnose isKotlinArrayOf index ⟨true, some ⟨true, parts⟩⟩ = some .capture := by
  simp [diagnose]

theorem accepts_definitely_non_null (isKotlinArrayOf : Bool) (index : Nat) :
    diagnose isKotlinArrayOf index ⟨true, some ⟨false, some ⟨2, 1, 1⟩⟩⟩ = none := by
  rfl

theorem ignores_missing_argument (isKotlinArrayOf : Bool) (index : Nat) :
    diagnose isKotlinArrayOf index ⟨true, none⟩ = none := by
  simp [diagnose]

end ParserProofs.ReifiedCallArguments

/- Original module: ReifiedTypeTokenCapture. -/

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

end ParserProofs.ReifiedTypeTokenCapture
