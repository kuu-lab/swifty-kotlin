namespace ParserProofs.FunctionValueSAM

inductive Query (ty : Type) : Type → Type where
  | samFunction (interface : ty) : Query ty (Option ty)
  | withParameterNullability (function parameter : ty) : Query ty ty
  | expressionType : Query ty (Option ty)
  | isFunction (type : ty) : Query ty Bool
  | hasWitness (source target : ty) : Query ty Bool
  | namedCallCandidateCount : Query ty Nat
  | candidateReturnsFunction (index : Nat) : Query ty Bool
  | wasSamConverted : Query ty Bool
  | isClass (type : ty) : Query ty Bool
  | isLambda : Query ty Bool
  | underlyingFunction : Query ty (Option ty)
  | mappedParameter : Query ty (Option ty)
  | isClassWhenNonNullable (type : ty) : Query ty Bool
  | isSubtype (source target : ty) : Query ty Bool

abbrev Ask (ty : Type) (m : Type → Type) := {result : Type} → Query ty result → m result

def expectedType [Monad m] (ask : Ask ty m) (parameter : ty) : m ty := do
  let some function ← ask (.samFunction parameter) | return parameter
  let expected ← ask (.withParameterNullability function parameter)
  if let some source ← ask .expressionType then
    if ← ask (.isFunction source) then return expected
    if ← ask (.hasWitness source expected) then return expected
  let count ← ask .namedCallCandidateCount
  if count == 0 then return parameter
  for index in [:count] do
    unless ← ask (.candidateReturnsFunction index) do return parameter
  return expected

structure Binding (ty : Type) where
  function : ty
  interface : ty
  rebindExpression : Bool
  deriving DecidableEq, Repr

def resolvedBinding [Monad m] (ask : Ask ty m) (isSpread : Bool) : m (Option (Binding ty)) := do
  if isSpread then return none
  let wasSamConverted ← ask .wasSamConverted
  let some expression ← ask .expressionType | return none
  let rebind ← if ← ask (.isClass expression) then
      (· && wasSamConverted) <$> ask .isLambda
    else pure false
  let source ← if rebind then
      (·.getD expression) <$> ask .underlyingFunction
    else pure expression
  let some interface ← ask .mappedParameter | return none
  unless rebind do
    if ← ask (.isClassWhenNonNullable expression) then
      if ← ask (.isSubtype expression interface) then return none
  let some function ← ask (.samFunction interface) | return none
  unless ← ask (.isFunction source) do
    unless ← ask (.hasWitness source function) do return none
  return some ⟨function, interface, rebind⟩

theorem spreadSkipsQueries [Monad m] (ask : Ask ty m) :
    resolvedBinding ask true = pure none := rfl

end ParserProofs.FunctionValueSAM
