import Std.Data.HashSet

namespace ParserProofs.ObjectLiteralOuterReceivers

structure SymbolFacts where
  isClass : Bool
  isInner : Bool
  isProperty : Bool
  isMutable : Bool

structure ReadGraph (m : Type → Type) where
  facts : UInt32 → m SymbolFacts
  parent : UInt32 → m (Option UInt32)
  supertypes : UInt32 → m (List UInt32)
  registeredChildren : UInt32 → m (List UInt32)

inductive CaptureKind where
  | outerClass
  | immutableProperty
  | mutableProperty

private def outerParent [Monad m] (graph : ReadGraph m) (child : UInt32) : m (Option UInt32) := do
  if !(← graph.facts child).isInner then
    return none
  let some parent ← graph.parent child | return none
  return if (← graph.facts parent).isClass then some parent else none

@[specialize] private def outerChain [Monad m] (graph : ReadGraph m)
    (emit : CaptureKind → UInt32 → m Unit) (enclosing : UInt32) : m (List UInt32) := do
  let mut current := enclosing
  let mut visited : Std.HashSet UInt32 := ({} : Std.HashSet UInt32).insert enclosing
  let mut roots := []
  -- Keep long lexical chains off the compiler worker's call stack.
  for _ in [:UInt32.size] do
    let some parent ← outerParent graph current | break
    if visited.contains parent then
      break
    emit .outerClass parent
    current := parent
    visited := visited.insert parent
    roots := parent :: roots
  return roots

@[specialize] private def reachableOwners [Monad m] (graph : ReadGraph m) (fuel : Nat)
    (pending : List UInt32) (visited : Std.HashSet UInt32) (owners : List UInt32) :
    m (List UInt32) := do
  match fuel, pending with
  | 0, _ | _, [] => pure owners
  | remaining + 1, owner :: rest =>
    if visited.contains owner then
      reachableOwners graph (remaining + 1) rest visited owners
    else
      let supers ← graph.supertypes owner
      reachableOwners graph remaining (supers.reverseAux rest) (visited.insert owner) (owner :: owners)
termination_by (fuel, pending.length)
decreasing_by
  · apply Prod.Lex.right
    simp
  · exact Prod.Lex.left _ _ (by omega)

def propertyCapture (facts : SymbolFacts) : Option CaptureKind :=
  if facts.isProperty then
    some (if facts.isMutable then .mutableProperty else .immutableProperty)
  else
    none

theorem mutablePropertyCapture (facts : SymbolFacts) :
    propertyCapture facts = some .mutableProperty ↔
      facts.isProperty = true ∧ facts.isMutable = true := by
  cases facts
  simp [propertyCapture]

theorem immutablePropertyCapture (facts : SymbolFacts) :
    propertyCapture facts = some .immutableProperty ↔
      facts.isProperty = true ∧ facts.isMutable = false := by
  cases facts
  simp [propertyCapture]

@[specialize] def plan [Monad m] (graph : ReadGraph m) (emit : CaptureKind → UInt32 → m Unit)
    (enclosing implicit : Option UInt32) : m Unit := do
  let roots ← match enclosing with
    | some owner => do
      let outerOwners ← outerChain graph emit owner
      pure (owner :: outerOwners)
    | none => pure implicit.toList
  let owners ← reachableOwners graph (UInt32.size + 1) roots {} []
  for owner in owners do
    if (← graph.facts owner).isClass then
      for child in ← graph.registeredChildren owner do
        if let some kind := propertyCapture (← graph.facts child) then
          emit kind child

end ParserProofs.ObjectLiteralOuterReceivers
