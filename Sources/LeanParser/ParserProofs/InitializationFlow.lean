import Init.Data.UInt.Bitwise
import Std.Data.HashMap.Lemmas

namespace ParserProofs.InitializationFlow

open Std

abbrev Fields := HashMap UInt64 UInt64

structure State where
  possible : Fields
  definite : Fields

abbrev Paths := HashMap UInt64 State

private def possibleMask (left right : UInt64) : UInt64 := left ||| right
private def definiteMask (left right : UInt64) : UInt64 := left &&& right

theorem possibleMask_bit (left right : UInt64) (bit : Nat) :
    (possibleMask left right).toBitVec.getLsbD bit =
      (left.toBitVec.getLsbD bit || right.toBitVec.getLsbD bit) := by
  simp [possibleMask]

theorem definiteMask_bit (left right : UInt64) (bit : Nat) :
    (definiteMask left right).toBitVec.getLsbD bit =
      (left.toBitVec.getLsbD bit && right.toBitVec.getLsbD bit) := by
  simp [definiteMask]

def joinPossible (left right : Fields) : Fields :=
  right.fold (init := left) fun fields block mask =>
    fields.insert block (possibleMask (fields.getD block 0) mask)

private def joinDefinite (left right : Fields) : Fields :=
  left.fold (init := ∅) fun fields block mask =>
    let both := definiteMask mask (right.getD block 0)
    if both == 0 then fields else fields.insert block both

def join (left right : State) : State :=
  ⟨joinPossible left.possible right.possible, joinDefinite left.definite right.definite⟩

def joinAt (paths : Paths) (exit : UInt64) (incoming : State) : State :=
  (paths[exit]?).elim incoming (fun existing => join existing incoming)

theorem joinAt_unreachable {paths : Paths} {exit : UInt64} (incoming : State)
    (h : paths[exit]? = none) : joinAt paths exit incoming = incoming := by
  simp [joinAt, h]

theorem joinAt_reachable {paths : Paths} {exit : UInt64} (existing incoming : State)
    (h : paths[exit]? = some existing) : joinAt paths exit incoming = join existing incoming := by
  simp [joinAt, h]

theorem joinAt_other_exit (paths : Paths) (existing incoming : State) {exit other : UInt64}
    (distinct : other ≠ exit) :
    joinAt (paths.insert other existing) exit incoming = joinAt paths exit incoming := by
  simp [joinAt, HashMap.getElem?_insert, distinct]

end ParserProofs.InitializationFlow
