namespace ParserProofs.TypeArgumentSubstitution

inductive Projection where
  | invariant
  | contravariant
  | covariant
  | star
  deriving DecidableEq

def compose (outer inner : Projection) : Projection :=
  match outer, inner with
  | .star, _ | _, .star => .star
  | .invariant, inner => inner
  | outer, _ => outer

theorem compose_assoc (outer middle inner : Projection) :
    compose (compose outer middle) inner = compose outer (compose middle inner) := by
  cases outer <;> cases middle <;> cases inner <;> rfl

theorem compose_star (outer : Projection) : compose outer .star = .star := by
  cases outer <;> rfl

theorem compose_invariant (outer : Projection) : compose outer .invariant = outer := by
  cases outer <;> rfl

theorem foldl_matches_recursive_unwind (chain : List Projection) (outer : Projection) :
    chain.foldl compose outer = compose outer (chain.foldr compose .invariant) := by
  induction chain generalizing outer with
  | nil => exact (compose_invariant outer).symm
  | cons next rest ih =>
    simp only [List.foldl_cons, List.foldr_cons]
    rw [ih, compose_assoc]

end ParserProofs.TypeArgumentSubstitution
