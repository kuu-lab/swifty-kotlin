namespace ParserProofs.NominalInvokeApplicability

inductive Tier where
  | member
  | dispatchExtension
  | scopedExtension
  deriving DecidableEq

inductive TierStatus where
  | empty
  | inapplicable
  | applicable
  deriving DecidableEq

def selectFrom [Monad m] (query : Tier → m TierStatus) :
    List Tier → Option Tier → m (Option Tier)
  | [], fallback => pure fallback
  | tier :: rest, fallback => do
    match ← query tier with
    | .empty => selectFrom query rest fallback
    | .inapplicable => selectFrom query rest (fallback.or (some tier))
    | .applicable => pure (some tier)

def select [Monad m] (query : Tier → m TierStatus) : m (Option Tier) :=
  selectFrom query [.member, .dispatchExtension, .scopedExtension] none

def lambdaMatchesArity (arity : Nat) (expectedArity : Option Nat) (acceptsUnknown : Bool) : Bool :=
  match expectedArity with
  | none => acceptsUnknown
  | some expected => if arity == 0 then expected <= 1 else arity == expected

theorem member_applicable_short_circuits [Monad m] [LawfulMonad m]
    (remaining : Tier → m TierStatus) :
    select (fun tier => match tier with
      | .member => pure TierStatus.applicable
      | _ => remaining tier) = pure (some .member) := by
  simp [select, selectFrom]

theorem first_nonempty_tier_is_fallback :
    select (m := Id) (fun tier => match tier with
      | .member => .empty
      | _ => .inapplicable) = some .dispatchExtension := rfl

theorem applicable_tier_precedes_fallback :
    select (m := Id) (fun tier => match tier with
      | .scopedExtension => .applicable
      | _ => .inapplicable) = some .scopedExtension := rfl

theorem implicit_lambda_arity (expected : Nat) (acceptsUnknown : Bool) :
    lambdaMatchesArity 0 (some expected) acceptsUnknown = true ↔ expected ≤ 1 := by
  simp [lambdaMatchesArity]

theorem explicit_lambda_arity (arity expected : Nat) (acceptsUnknown : Bool) :
    lambdaMatchesArity (arity + 1) (some expected) acceptsUnknown = true ↔ arity + 1 = expected := by
  simp [lambdaMatchesArity]

end ParserProofs.NominalInvokeApplicability
