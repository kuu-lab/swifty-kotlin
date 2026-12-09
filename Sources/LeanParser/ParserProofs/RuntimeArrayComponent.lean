import Std

namespace ParserProofs.RuntimeArrayComponent

inductive Projection where
  | invariant (type : UInt32)
  | out (type : UInt32)
  | in_
  | star
  deriving DecidableEq, Repr

def elementType (anyType : UInt32) : Projection → UInt32
  | .invariant type | .out type => type
  | .in_ | .star => anyType

structure Lookup (m : Type → Type) where
  normalize : UInt32 → m UInt32
  parameter : UInt32 → m (Option UInt32)
  isReified : UInt32 → m Bool
  firstBound : UInt32 → m (Option UInt32)
  projection : UInt32 → m (Option Projection)

inductive Plan where
  | unknown
  | descriptors (reified : Option UInt32) (classifiers : List UInt32)
  deriving DecidableEq, Repr

def walk [Monad m] (lookup : Lookup m) (anyType : UInt32) (useReified : Bool)
    (input : UInt32) (activeTypes activeParameters classifiers : List UInt32) (fuel : Nat) : m Plan := do
  let type ← lookup.normalize input
  match fuel with
  | 0 => return .unknown
  | fuel + 1 =>
    if activeTypes.contains type then return .unknown
    let activeTypes := type :: activeTypes
    if let some parameter ← lookup.parameter type then
      if useReified then
        if ← lookup.isReified parameter then
          return .descriptors (some parameter) classifiers
      if activeParameters.contains parameter then return .unknown
      let bound ← lookup.firstBound parameter
      walk lookup anyType useReified (bound.getD anyType)
        activeTypes (parameter :: activeParameters) classifiers fuel
    else
      let classifiers := type :: classifiers
      match ← lookup.projection type with
      | none => return .descriptors none classifiers
      | some projection =>
        walk lookup anyType useReified (elementType anyType projection)
          activeTypes activeParameters classifiers fuel

def plan [Monad m] (lookup : Lookup m) (anyType : UInt32) (useReified : Bool)
    (input : UInt32) : m Plan :=
  walk lookup anyType useReified input [] [] [] 64

theorem exhausted_discards_classifiers (lookup : Lookup Id) (anyType input : UInt32)
    (useReified : Bool) (types parameters classifiers : List UInt32) :
    walk lookup anyType useReified input types parameters classifiers 0 = .unknown := rfl

theorem repeated_type_discards_classifiers (lookup : Lookup Id) (anyType input : UInt32)
    (useReified : Bool) (types parameters classifiers : List UInt32) (fuel : Nat)
    (h : types.contains (lookup.normalize input) = true) :
    walk lookup anyType useReified input types parameters classifiers (fuel + 1) = .unknown := by
  rw [walk]
  change (if types.contains (lookup.normalize input) then Plan.unknown else _) = Plan.unknown
  rw [if_pos h]

end ParserProofs.RuntimeArrayComponent
