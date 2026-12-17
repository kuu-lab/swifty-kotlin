import Std.Data.HashSet

set_option warningAsError true

namespace ParserProofs.ErasedVirtualReceiver

inductive Node where
  | other
  | nonNullAny
  | parameter (symbol : Nat) (reified nullable : Bool) (bound nullableBound : Nat)
  deriving Repr, DecidableEq

inductive Receiver where
  | single (index : Nat)
  | intersection (indices : List Nat)

def selectParameter (nodeAt : Nat → Option Node) : Receiver → Option Nat
  | .single index =>
    match nodeAt index with
    | some (.parameter _ false _ _ _) => some index
    | _ => none
  | .intersection [left, right] =>
    match nodeAt left, nodeAt right with
    | some (.parameter _ false _ _ _), some .nonNullAny => some left
    | some .nonNullAny, some (.parameter _ false _ _ _) => some right
    | _, _ => none
  | .intersection _ => none

def followBounds (nodeAt : Nat → Option Node) :
    Nat → Std.HashSet Nat → Nat → Option Nat
  | 0, _, _ => none
  | fuel + 1, visited, index =>
    match nodeAt index with
    | none => none
    | some (.parameter symbol _ nullable bound nullableBound) =>
      if visited.contains symbol then none
      else followBounds nodeAt fuel (visited.insert symbol) (if nullable then nullableBound else bound)
    | some _ => some index

def erasure (nodeAt : Nat → Option Node) (nodeCount : Nat) (receiver : Receiver) : Option Nat :=
  (selectParameter nodeAt receiver).bind (followBounds nodeAt nodeCount {})

theorem reified_receiver_has_no_erasure (nodeAt : Nat → Option Node) (nodeCount index symbol bound nullableBound : Nat)
    (nullable : Bool) (h : nodeAt index = some (.parameter symbol true nullable bound nullableBound)) :
    erasure nodeAt nodeCount (.single index) = none := by
  simp [erasure, selectParameter, h]

theorem revisiting_a_parameter_has_no_erasure (nodeAt : Nat → Option Node) (fuel index symbol bound nullableBound : Nat)
    (visited : Std.HashSet Nat) (reified nullable : Bool)
    (node : nodeAt index = some (.parameter symbol reified nullable bound nullableBound))
    (seen : visited.contains symbol = true) :
    followBounds nodeAt (fuel + 1) visited index = none := by
  simp [followBounds, node, seen]

def needsCheckcast (hasName isEnum isInterface isSynthetic erasureCoversOwner : Bool) : Bool :=
  hasName && !isEnum && !(isInterface && isSynthetic) && !erasureCoversOwner

theorem covered_owner_needs_no_checkcast (hasName isEnum isInterface isSynthetic : Bool) :
    needsCheckcast hasName isEnum isInterface isSynthetic true = false := by
  simp [needsCheckcast]

end ParserProofs.ErasedVirtualReceiver
