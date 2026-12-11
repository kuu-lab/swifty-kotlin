namespace ParserProofs.ArrayListConstructorPlan

inductive Action where
  | empty
  | collectionCopy
  | initialCapacity
  deriving DecidableEq, Repr

structure Input where
  argumentCount : Nat
  signatureParameterCount : Nat
  hasResolvedConstructor : Bool
  signatureParameterIsCollection : Bool
  firstArgumentIsCollection : Bool
  secondArgumentIsCollection : Bool
  deriving DecidableEq, Repr

structure Decision where
  dropSyntheticReceiver : Bool
  action : Action
  deriving DecidableEq, Repr

def plan (input : Input) : Decision := Id.run do
  let dropSyntheticReceiver :=
    input.hasResolvedConstructor && input.argumentCount == input.signatureParameterCount + 1
  let argumentCount := input.argumentCount - if dropSyntheticReceiver then 1 else 0
  let firstArgumentIsCollection :=
    if dropSyntheticReceiver then input.secondArgumentIsCollection else input.firstArgumentIsCollection
  let resolvedCopyConstructor :=
    input.hasResolvedConstructor && input.signatureParameterCount == 1 && input.signatureParameterIsCollection
  let action :=
    if argumentCount == 1 && (resolvedCopyConstructor || firstArgumentIsCollection) then
      Action.collectionCopy
    else if argumentCount == 1 then
      Action.initialCapacity
    else
      Action.empty
  return { dropSyntheticReceiver, action }

theorem drop_synthetic_receiver_matches_signature_arity (input : Input) :
    (plan input).dropSyntheticReceiver =
      (input.hasResolvedConstructor && input.argumentCount == input.signatureParameterCount + 1) := by
  rfl

end ParserProofs.ArrayListConstructorPlan
