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

/-- Automatic wildcard selection for an unprojected argument (or a projection
    redundant with the declaration-site variance). Final argument types make a
    covariant wildcard redundant because it cannot name a subtype; contravariant
    wildcards remain useful even for final argument types. @JvmWildcard forces
    the declaration-site wildcard, while suppression dominates forcing. -/
def automaticVariancePrefix (declVariance : Variance)
    (parameterPosition suppressed argumentFinal forcedWildcard : Bool) : SigPrefix :=
  if suppressed then
    .empty
  else if forcedWildcard then
    match declVariance with
    | .vOut => .plus
    | .vIn => .minus
    | .vInvariant => .empty
  else if parameterPosition then
    match declVariance with
    | .vOut => if argumentFinal then .empty else .plus
    | .vIn => .minus
    | .vInvariant => .empty
  else .empty

/-- Select the JVM signature wildcard prefix. A use-site projection that differs
    from the declaration-site variance is semantically meaningful and therefore
    stays explicit even for final types or suppressed automatic wildcards. A
    projection that repeats the declaration-site variance is redundant in Kotlin
    and follows the automatic declaration-site rule. -/
def variancePrefix (kind : ArgKind) (declVariance : Variance)
    (parameterPosition suppressed argumentFinal forcedWildcard : Bool) : SigPrefix :=
  match kind, declVariance with
  | .star, _ => .starPrefix
  | .inKind, .vIn =>
      automaticVariancePrefix declVariance parameterPosition suppressed argumentFinal forcedWildcard
  | .inKind, _ => .minus
  | .outKind, .vOut =>
      automaticVariancePrefix declVariance parameterPosition suppressed argumentFinal forcedWildcard
  | .outKind, _ => .plus
  | .invariant, _ =>
      automaticVariancePrefix declVariance parameterPosition suppressed argumentFinal forcedWildcard

theorem star_always_star (declVariance : Variance) (parameterPosition suppressed argumentFinal forcedWildcard : Bool) :
    variancePrefix .star declVariance parameterPosition suppressed argumentFinal forcedWildcard = .starPrefix := by
  cases declVariance <;> cases parameterPosition <;> cases suppressed <;> cases argumentFinal <;> cases forcedWildcard <;> rfl

theorem nonredundant_use_site_variance_wins (parameterPosition suppressed argumentFinal forcedWildcard : Bool) :
    variancePrefix .inKind .vOut parameterPosition suppressed argumentFinal forcedWildcard = .minus
    ∧ variancePrefix .inKind .vInvariant parameterPosition suppressed argumentFinal forcedWildcard = .minus
    ∧ variancePrefix .outKind .vIn parameterPosition suppressed argumentFinal forcedWildcard = .plus
    ∧ variancePrefix .outKind .vInvariant parameterPosition suppressed argumentFinal forcedWildcard = .plus := by
  cases parameterPosition <;> cases suppressed <;> cases argumentFinal <;> cases forcedWildcard <;> exact ⟨rfl, rfl, rfl, rfl⟩

theorem automatic_final_no_covariant_prefix (parameterPosition suppressed : Bool) :
    automaticVariancePrefix .vOut parameterPosition suppressed true false = .empty := by
  cases parameterPosition <;> cases suppressed <;> rfl

theorem automatic_final_contravariant_parameter_keeps_prefix :
    automaticVariancePrefix .vIn true false true false = .minus := rfl

theorem automatic_nonfinal_parameter_follows_declaration (declVariance : Variance) :
    automaticVariancePrefix declVariance true false false false =
      (match declVariance with
       | .vOut => .plus
       | .vIn => .minus
       | .vInvariant => .empty) := by
  cases declVariance <;> rfl

theorem forced_declaration_variance_ignores_position_and_finality (declVariance : Variance) (parameterPosition argumentFinal : Bool) :
    automaticVariancePrefix declVariance parameterPosition false argumentFinal true =
      (match declVariance with
       | .vOut => .plus
       | .vIn => .minus
       | .vInvariant => .empty) := by
  cases declVariance <;> cases parameterPosition <;> cases argumentFinal <;> rfl

theorem suppression_dominates_forcing (declVariance : Variance) (parameterPosition argumentFinal : Bool) :
    automaticVariancePrefix declVariance parameterPosition true argumentFinal true = .empty := by
  cases declVariance <;> cases parameterPosition <;> cases argumentFinal <;> rfl

theorem redundant_projection_follows_automatic_rule (_declVariance : Variance) (parameterPosition suppressed argumentFinal forcedWildcard : Bool) :
    variancePrefix .outKind .vOut parameterPosition suppressed argumentFinal forcedWildcard =
      automaticVariancePrefix .vOut parameterPosition suppressed argumentFinal forcedWildcard
    ∧ variancePrefix .inKind .vIn parameterPosition suppressed argumentFinal forcedWildcard =
      automaticVariancePrefix .vIn parameterPosition suppressed argumentFinal forcedWildcard := by
  cases parameterPosition <;> cases suppressed <;> cases argumentFinal <;> cases forcedWildcard <;> exact ⟨rfl, rfl⟩

end ParserProofs
