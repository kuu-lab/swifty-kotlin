import ParserProofs.DeclarationVisibility
import Std.Data.HashSet

namespace ParserProofs.InheritedPropertyVisibility

open DeclarationVisibility

structure Property where
  name : UInt32
  visibility : Visibility

inductive Member where
  | missing
  | other
  | property (info : Property)

structure SourceProperty where
  name : UInt32
  modifiers : Modifiers
  isOverride : Bool

structure Graph (m : Type → Type) where
  parents : UInt32 → m (List UInt32)
  children : UInt32 → m (List UInt32)
  member : UInt32 → m Member
  owner : UInt32 → m (Option UInt32)
  sourceProperty : UInt32 → m (Option SourceProperty)

def Property.matches (property : Property) (name : UInt32) : Bool :=
  property.name == name && decide (property.visibility ≠ .privateScope)

theorem matches_iff (property : Property) (name : UInt32) :
    property.matches name = true ↔
      property.name = name ∧ property.visibility ≠ .privateScope := by
  simp [Property.matches]

def SourceProperty.inheritsVisibility (property : SourceProperty) : Bool :=
  let modifiers := property.modifiers
  property.isOverride &&
    !(modifiers.hasPublic || modifiers.hasInternal || modifiers.hasProtected || modifiers.hasPrivate)

@[specialize] private def firstInGraph [Monad m] (start : List UInt32)
    (excluding : UInt32) (step : UInt32 → m (Sum (List UInt32) α)) : m (Option α) := do
  let mut visited := ({} : Std.HashSet UInt32).insert excluding
  let mut pending := start
  repeat
    let current :: siblings := pending | break
    pending := siblings
    unless visited.contains current do
      visited := visited.insert current
      match ← step current with
      | .inl next => pending := next ++ siblings
      | .inr result => return some result
  return none

@[specialize] def nearestOverriddenProperty [Monad m] (graph : Graph m) (owner name : UInt32) :
    m (Option UInt32) := do
  firstInGraph (← graph.parents owner) owner fun current => do
    if let .missing := ← graph.member current then
      return .inl []
    for child in ← graph.children current do
      if let .property property := ← graph.member child then
        if property.matches name then return .inr child
    return .inl (← graph.parents current)

@[specialize] private def baseProperty [Monad m] (graph : Graph m) (id name : UInt32) :
    m (List UInt32) := do
  let some owner ← graph.owner id | return []
  return (← nearestOverriddenProperty graph owner name).toList

@[specialize] def inheritedVisibility [Monad m] (graph : Graph m) (property : UInt32) :
    m (Option Visibility) := do
  let .property root ← graph.member property | return none
  firstInGraph (← baseProperty graph property root.name) property fun current => do
    let .property member ← graph.member current | return .inl []
    let some source ← graph.sourceProperty current | return .inr member.visibility
    if source.inheritsVisibility then
      return .inl (← baseProperty graph current source.name)
    return .inr (declaredVisibility source.modifiers)

end ParserProofs.InheritedPropertyVisibility
