-- KUU-4898: use-site projection subtyping. Star and invalid projections are
-- settled structurally; matched in/out/invariant pairs query the type oracle
-- in the direction their polarity dictates, and mismatched polarities are
-- rejected so no substitution may widen the read/write allowance.

namespace ParserProofs

/-- The use-site projection shape (the payload type is the oracle's concern). -/
inductive ProjectionKind where
  | invariant
  | out
  | input  -- `in`
  | star
  | invalid
  deriving DecidableEq

/-- The oracle directions the comparison needs: forward is `left <: right`
    on the payload types, backward the reverse. -/
structure ProjectionOracle where
  forward : Bool
  backward : Bool

/-- Acceptance for a matched pair of projections. -/
def pairAccepted : ProjectionKind → ProjectionKind → ProjectionOracle → Bool
  | .invariant, .invariant, oracle => oracle.forward && oracle.backward
  | .invariant, .out, oracle => oracle.forward
  | .invariant, .input, oracle => oracle.backward
  | .out, .out, oracle => oracle.forward
  | .input, .input, oracle => oracle.backward
  | _, _, _ => false

/-- Full projection subtyping mirroring `isProjectionSubtype`: a star target
    accepts everything except an invalid source; invalid on either side is
    rejected; a star source is rejected for non-star targets. -/
def projectionSubtype (lhs rhs : ProjectionKind) (oracle : ProjectionOracle) : Bool :=
  match rhs with
  | .star => lhs != .invalid
  | .invalid => false
  | _ =>
      match lhs with
      | .star => false
      | .invalid => false
      | l => pairAccepted l rhs oracle

/-- A star target admits any valid source. -/
theorem star_target_admits (oracle : ProjectionOracle) :
    projectionSubtype .invariant .star oracle = true ∧
    projectionSubtype .out .star oracle = true ∧
    projectionSubtype .input .star oracle = true := ⟨rfl, rfl, rfl⟩

/-- An invalid source is never admitted, even by a star target. -/
theorem invalid_source_rejected (rhs : ProjectionKind) (oracle : ProjectionOracle) :
    projectionSubtype .invalid rhs oracle = false := by
  cases rhs <;> rfl

/-- Mismatched polarities are rejected: an `out` source cannot flow into an
    `in` target regardless of the oracle. -/
theorem polarity_mismatch_rejected (oracle : ProjectionOracle) :
    projectionSubtype .out .input oracle = false ∧
    projectionSubtype .input .out oracle = false := ⟨rfl, rfl⟩

/-- Invariant-invariant requires both directions: either alone is
    insufficient, preventing one-sided widening substitutions. -/
theorem invariant_requires_both (forward backward : Bool) :
    projectionSubtype .invariant .invariant ⟨forward, backward⟩ = (forward && backward) := rfl

/-- The contravariant pair uses only the reversed oracle direction. -/
theorem in_pair_uses_backward (forward backward : Bool) :
    projectionSubtype .input .input ⟨forward, backward⟩ = backward := rfl

/-- The covariant pair uses only the forward oracle direction. -/
theorem out_pair_uses_forward (forward backward : Bool) :
    projectionSubtype .out .out ⟨forward, backward⟩ = forward := rfl

end ParserProofs
