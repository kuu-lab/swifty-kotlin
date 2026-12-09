namespace ParserProofs.FunctionCallableArgumentShape

inductive CallSite where
  | boundValue
  | memberProperty
  | extensionProperty
  deriving DecidableEq

inductive ReceiverPlacement where
  | bound
  | explicit
  | dispatch
  deriving DecidableEq

def receiverPlacement (site : CallSite) (hasReceiver : Bool)
    (parameterCount inferredCount : Nat) : Option ReceiverPlacement :=
  if !hasReceiver then some .bound
  else match site with
    | .boundValue => some .bound
    | .extensionProperty => some .explicit
    | .memberProperty =>
      if inferredCount == parameterCount + 1 then some .explicit
      else if inferredCount == parameterCount then some .dispatch
      else none

inductive IntegerParameter where
  | byte | short | long | ubyte | ushort | ulong | other

inductive ArgumentEvidence where
  | incompatible
  | typeParameter
  | subtype
  | signedIntegerLiteral (value : Int) (parameter : IntegerParameter)
  | unsignedIntegerLiteral (value : Nat) (parameter : IntegerParameter)
  | compatibleCallableReference
  | acceptsUnknownLambdaArity
  | lambdaArity (actual expected : Nat)

def argumentAccepts : ArgumentEvidence → Bool
  | .incompatible => false
  | .lambdaArity 0 expected => expected <= 1
  | .lambdaArity actual expected => actual == expected
  | .signedIntegerLiteral value .byte => -128 <= value && value <= 127
  | .signedIntegerLiteral value .short => -32768 <= value && value <= 32767
  | .signedIntegerLiteral _ .long => true
  | .unsignedIntegerLiteral value .ubyte => value <= 255
  | .unsignedIntegerLiteral value .ushort => value <= 65535
  | .unsignedIntegerLiteral _ .ulong => true
  | .signedIntegerLiteral .. | .unsignedIntegerLiteral .. => false
  | .typeParameter | .subtype | .compatibleCallableReference | .acceptsUnknownLambdaArity => true

def acceptsArguments [Monad m] (argumentAcceptsAt : Nat → Bool → m Bool)
    (receiverIsExplicit : Bool) (index : Nat) : Nat → m Bool
  | 0 => pure true
  | remaining + 1 => do
    if ← argumentAcceptsAt index receiverIsExplicit then
      acceptsArguments argumentAcceptsAt receiverIsExplicit (index + 1) remaining
    else pure false

def accepts [Monad m] (site : CallSite) (hasReceiver nonNull hasTypeArguments hasLabels hasSpread : Bool)
    (parameterCount inferredCount argumentCount : Nat) (dispatchMatches : Unit → m Bool)
    (argumentAcceptsAt : Nat → Bool → m Bool) : m Bool := do
  if site != .boundValue && hasTypeArguments then return false
  let some placement := receiverPlacement site hasReceiver parameterCount inferredCount
    | return false
  if placement == .dispatch then
    if !(← dispatchMatches ()) then return false
  let receiverIsExplicit := placement == .explicit
  let expectedCount := parameterCount + (if receiverIsExplicit then 1 else 0)
  if !nonNull || hasLabels || hasSpread || argumentCount != expectedCount then return false
  acceptsArguments argumentAcceptsAt receiverIsExplicit 0 argumentCount

theorem member_explicit_receiver (parameterCount : Nat) :
    receiverPlacement .memberProperty true parameterCount (parameterCount + 1) = some .explicit := by
  simp [receiverPlacement]

theorem member_dispatch_receiver (parameterCount : Nat) :
    receiverPlacement .memberProperty true parameterCount parameterCount = some .dispatch := by
  simp [receiverPlacement]

theorem extension_receiver_requires_an_argument (parameterCount inferredCount : Nat) :
    receiverPlacement .extensionProperty true parameterCount inferredCount = some .explicit := rfl

theorem implicit_lambda_arity (expected : Nat) :
    argumentAccepts (.lambdaArity 0 expected) = true ↔ expected ≤ 1 := by
  simp [argumentAccepts]

theorem explicit_lambda_arity (actual expected : Nat) :
    argumentAccepts (.lambdaArity (actual + 1) expected) = true ↔ actual + 1 = expected := by
  simp [argumentAccepts]

theorem byte_literal_range (value : Int) :
    argumentAccepts (.signedIntegerLiteral value .byte) = true ↔ -128 ≤ value ∧ value ≤ 127 := by
  simp [argumentAccepts]

theorem ubyte_literal_range (value : Nat) :
    argumentAccepts (.unsignedIntegerLiteral value .ubyte) = true ↔ value ≤ 255 := by
  simp [argumentAccepts]

theorem stops_at_incompatible_argument [Monad m] [LawfulMonad m] (rest : Nat → Bool → m Bool)
    (explicit : Bool) (remaining : Nat) :
    acceptsArguments (fun index receiver => if index == 0 then pure false else rest index receiver)
      explicit 0 (remaining + 1) = pure false := by
  simp [acceptsArguments]

end ParserProofs.FunctionCallableArgumentShape
