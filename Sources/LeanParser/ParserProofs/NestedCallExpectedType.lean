set_option warningAsError true

namespace ParserProofs.NestedCallExpectedType

inductive Shape where
  | any
  | nullableAny
  | nominal (symbol : UInt32) (arity : Nat)
  | other

inductive Projection where
  | invariant (type : UInt32)
  | covariant (type : UInt32)
  | contravariant (type : UInt32)
  | star

def Projection.type? : Projection → Option UInt32
  | .invariant type | .covariant type | .contravariant type => some type
  | .star => none

def Shape.isAny : Shape → Bool
  | .any | .nullableAny => true
  | _ => false

structure TypeView (m : Type → Type) where
  shape : UInt32 → m Shape
  argument : UInt32 → Nat → m Projection

def refines [Monad m] (view : TypeView m)
    (inferred expected : UInt32) (inferredShape expectedShape : Shape) : Nat → m Bool
  | 0 => pure false
  | fuel + 1 => do
    let .nominal inferredSymbol inferredArity := inferredShape | return false
    let .nominal expectedSymbol expectedArity := expectedShape | return false
    if inferredSymbol != expectedSymbol || inferredArity != expectedArity then
      return false
    for index in [:inferredArity] do
      let some inferredType := (← view.argument inferred index).type? | continue
      let some expectedType := (← view.argument expected index).type? | continue
      let inferredChild ← view.shape inferredType
      if inferredChild.isAny then
        if !(← view.shape expectedType).isAny then
          return true
      else if let .nominal .. := inferredChild then
        if ← refines view inferredType expectedType inferredChild (← view.shape expectedType) fuel then
          return true
    return false

def refinesAnyArgument [Monad m] (view : TypeView m) (inferred expected : UInt32) : m Bool := do
  refines view inferred expected (← view.shape inferred) (← view.shape expected) 4

inductive CandidateSource where
  | original
  | linkedHashMap

structure ConcretePlan where
  source : CandidateSource
  invariantArguments : Array UInt32

def candidateSource [Monad m] (original : Shape) (boundArity : Nat)
    (isLinkedHashMapConstructor : m Bool) : m (Option CandidateSource) := do
  match original with
  | .nominal _ arity =>
    return if arity == boundArity then some .original else none
  | .any =>
    if boundArity != 2 then
      return none
    if ← isLinkedHashMapConstructor then
      return some .linkedHashMap
    return none
  | .nullableAny | .other => return none

def concretePlan [Monad m] (view : TypeView m) (original bound : UInt32)
    (isLinkedHashMapConstructor : m Bool) : m (Option ConcretePlan) := do
  let .nominal _ boundArity ← view.shape bound | return none
  let some source ← candidateSource (← view.shape original) boundArity isLinkedHashMapConstructor
    | return none
  let mut arguments := #[]
  for index in [:boundArity] do
    let some type := (← view.argument bound index).type? | return none
    arguments := arguments.push type
  return some ⟨source, arguments⟩

theorem refines_at_limit [Monad m] (view : TypeView m) (inferred expected : UInt32)
    (inferredShape expectedShape : Shape) :
    refines view inferred expected inferredShape expectedShape 0 = pure false := rfl

theorem linked_hash_map_source_iff (original : Shape) (arity : Nat) (constructor : Bool) :
    (candidateSource (m := Id) original arity constructor = some .linkedHashMap) ↔
      (match original with | .any => True | _ => False) ∧ arity = 2 ∧ constructor = true := by
  cases original with
  | any => by_cases h : arity = 2 <;> cases constructor <;> simp [candidateSource, h, bind, pure]
  | nullableAny | other => simp [candidateSource]
  | nominal symbol originalArity =>
    by_cases h : originalArity = arity
    · simp [candidateSource, h]
      intro collision
      cases collision
    · simp [candidateSource, h]

end ParserProofs.NestedCallExpectedType
