namespace ParserProofs

inductive ArgKind where
  | invariant
  | inKind
  | outKind
  | star
  deriving DecidableEq, Repr

inductive Variance where
  | vIn
  | vOut
  | vInvariant
  deriving DecidableEq, Repr

inductive SigPrefix where
  | plus
  | minus
  | starPrefix
  | empty
  deriving DecidableEq, Repr

def variancePrefix (kind : ArgKind) (declVariance : Variance) (parameterPosition suppressed : Bool) : SigPrefix :=
  match kind with
  | .star => .starPrefix
  | .inKind => .minus
  | .outKind => .plus
  | .invariant =>
    if parameterPosition && !suppressed then
      match declVariance with
      | .vOut => .plus
      | .vIn => .minus
      | .vInvariant => .empty
    else .empty

theorem star_always_star (declVariance : Variance) (parameterPosition suppressed : Bool) :
    variancePrefix .star declVariance parameterPosition suppressed = .starPrefix := by
  cases declVariance <;> cases parameterPosition <;> cases suppressed <;> rfl

theorem use_site_variance_wins (declVariance : Variance) (parameterPosition suppressed : Bool) :
    variancePrefix .inKind declVariance parameterPosition suppressed = .minus
    ∧ variancePrefix .outKind declVariance parameterPosition suppressed = .plus := by
  cases declVariance <;> cases parameterPosition <;> cases suppressed <;> exact ⟨rfl, rfl⟩

theorem invariant_no_position_no_prefix (declVariance : Variance) (suppressed : Bool) :
    variancePrefix .invariant declVariance false suppressed = .empty := by
  cases declVariance <;> cases suppressed <;> rfl

theorem invariant_suppressed_no_prefix (declVariance : Variance) (parameterPosition : Bool) :
    variancePrefix .invariant declVariance parameterPosition true = .empty := by
  cases declVariance <;> cases parameterPosition <;> rfl

end ParserProofs
