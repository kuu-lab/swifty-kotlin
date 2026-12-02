namespace ParserProofs.ProjectionComposition

inductive Variance where
  | invariant
  | out
  | «in»
  deriving DecidableEq

inductive UseSite where
  | invariant
  | out
  | «in»
  | star
  deriving DecidableEq

inductive Projection where
  | invariant
  | out
  | «in»
  | star
  | invalid
  deriving DecidableEq

def compose (declaration : Variance) : UseSite → Projection
  | .star => .star
  | .invariant =>
    match declaration with
    | .invariant => .invariant
    | .out => .out
    | .«in» => .«in»
  | .out => if declaration = .«in» then .invalid else .out
  | .«in» => if declaration = .out then .invalid else .«in»

theorem star_stays_star (declaration : Variance) :
    compose declaration .star = .star := rfl

theorem invariant_declaration_preserves_use_site (useSite : UseSite) :
    compose .invariant useSite =
      match useSite with
      | .invariant => .invariant
      | .out => .out
      | .«in» => .«in»
      | .star => .star := by
  cases useSite <;> rfl

theorem invariant_use_site_adopts_declaration (declaration : Variance) :
    compose declaration .invariant =
      match declaration with
      | .invariant => .invariant
      | .out => .out
      | .«in» => .«in» := rfl

theorem conflicting_exactly_when_opposite (declaration : Variance) (useSite : UseSite) :
    compose declaration useSite = .invalid ↔
      (declaration = .out ∧ useSite = .«in») ∨
      (declaration = .«in» ∧ useSite = .out) := by
  cases declaration <;> cases useSite <;> decide

-- A matching use-site projection is redundant and keeps its direction (KUU-1381).
theorem matching_directions_stay_the_same :
    compose .out .out = .out ∧ compose .«in» .«in» = .«in» := by
  decide

end ParserProofs.ProjectionComposition
