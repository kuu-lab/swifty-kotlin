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

def composeSubstitution (outer inner : UseSite) : UseSite × Bool :=
  let variance : Option Variance := match outer with
    | .invariant => some .invariant
    | .out => some .out
    | .«in» => some .«in»
    | .star => none
  match variance with
  | none => (.star, false)
  | some variance =>
    match compose variance inner with
    | .invalid => (outer, true)
    | .invariant => (.invariant, false)
    | .out => (.out, false)
    | .«in» => (.«in», false)
    | .star => (.star, false)

theorem substitution_projection (outer inner : UseSite) :
    (composeSubstitution outer inner).1 =
      (if inner = .star then .star else if outer = .invariant then inner else outer) := by
  cases outer <;> cases inner <;> decide

theorem substitution_conflict (outer inner : UseSite) :
    (composeSubstitution outer inner).2 = true ↔
      (outer = .out ∧ inner = .«in») ∨ (outer = .«in» ∧ inner = .out) := by
  cases outer <;> cases inner <;> decide

structure SubstitutionStep where
  projection : UseSite
  nextIndex : Nat

def SubstitutionStep.continues (step : SubstitutionStep) (index : Nat) : Bool :=
  decide (step.projection ≠ .star ∧ step.nextIndex = index + 1)

theorem substitution_back_edge_stops (step : SubstitutionStep) (index : Nat)
    (backEdge : step.nextIndex ≤ index) : step.continues index = false := by
  apply decide_eq_false
  intro h
  omega

def substitutionTerminal (steps : Array SubstitutionStep) : Nat := Id.run do
  for index in [:steps.size] do
    if let some step := steps[index]? then
      if !step.continues index then return index
  return steps.size - 1

structure SubstitutionResolution where
  terminal : Nat
  projection : UseSite
  conflicts : Nat

def resolveSubstitution (steps : Array SubstitutionStep) : SubstitutionResolution := Id.run do
  let terminal := substitutionTerminal steps
  let mut projection := (steps[terminal]?.map (·.projection)).getD .star
  let mut conflicts := 0
  for offset in [:terminal] do
    if let some step := steps[terminal - offset - 1]? then
      let (updated, conflict) := composeSubstitution step.projection projection
      projection := updated
      if conflict then conflicts := conflicts + 1
  return ⟨terminal, projection, conflicts⟩

end ParserProofs.ProjectionComposition
