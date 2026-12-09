namespace ExpectActualFunctionSignature

inductive Check where
  | parameterCount
  | suspend
  | vararg
  | reified
  | classTypeParameterCount
  | ownerTypeParameters
  | bindTypeParameter
  | firstUpperBounds
  | allUpperBounds
  | receiver
  | parameters
  | returnType
  deriving DecidableEq

def matchSignature [Monad m] (check : Check → Nat → m Bool)
    (expectTypeParameters actualTypeParameters : Nat) (deferReturnType : Bool) : m Bool := do
  for shape in [Check.parameterCount, .suspend, .vararg, .reified, .classTypeParameterCount] do
    unless ← check shape 0 do return false
  let _ ← check .ownerTypeParameters 0
  if expectTypeParameters != actualTypeParameters then return false
  for index in List.range expectTypeParameters do
    let _ ← check .bindTypeParameter index
  for types in [Check.firstUpperBounds, .allUpperBounds, .receiver, .parameters] do
    unless ← check types 0 do return false
  if deferReturnType then return true
  check .returnType 0

private def trace (accept : Check → Bool) (expectCount actualCount : Nat) (deferReturnType : Bool) :
    Bool × List (Check × Nat) :=
  (matchSignature (m := StateM (List (Check × Nat))) (fun stage index => do
    modify (· ++ [(stage, index)])
    return accept stage) expectCount actualCount deferReturnType).run []

theorem shapeFailureSkipsOwnerAndTypes :
    trace (· != .vararg) 1 1 false =
      (false, [(.parameterCount, 0), (.suspend, 0), (.vararg, 0)]) := by decide

theorem ownerLookupPrecedesCallableArityRejection :
    trace (fun _ => true) 1 2 false =
      (false, [(.parameterCount, 0), (.suspend, 0), (.vararg, 0), (.reified, 0),
        (.classTypeParameterCount, 0), (.ownerTypeParameters, 0)]) := by decide

theorem boundFailureSkipsReceiverParametersAndReturn :
    trace (· != .allUpperBounds) 2 2 false =
      (false, [(.parameterCount, 0), (.suspend, 0), (.vararg, 0), (.reified, 0),
        (.classTypeParameterCount, 0), (.ownerTypeParameters, 0), (.bindTypeParameter, 0),
        (.bindTypeParameter, 1), (.firstUpperBounds, 0), (.allUpperBounds, 0)]) := by decide

theorem deferredReturnStillChecksInputs :
    trace (· != .returnType) 0 0 true =
      (true, [(.parameterCount, 0), (.suspend, 0), (.vararg, 0), (.reified, 0),
        (.classTypeParameterCount, 0), (.ownerTypeParameters, 0), (.firstUpperBounds, 0),
        (.allUpperBounds, 0), (.receiver, 0), (.parameters, 0)]) := by decide

theorem strictReturnChecksResult :
    trace (· != .returnType) 0 0 false =
      (false, [(.parameterCount, 0), (.suspend, 0), (.vararg, 0), (.reified, 0),
        (.classTypeParameterCount, 0), (.ownerTypeParameters, 0), (.firstUpperBounds, 0),
        (.allUpperBounds, 0), (.receiver, 0), (.parameters, 0), (.returnType, 0)]) := by decide

end ExpectActualFunctionSignature
