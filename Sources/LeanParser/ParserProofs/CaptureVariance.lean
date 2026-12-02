-- KUU-4901: variance composition for captured-type upper-bound approximation.
-- Whether an occurrence position admits approximation without introducing
-- assumptions beyond the original upper bound depends on the composed
-- variance: invariant anywhere dominates, and opposing polarities flip.

namespace ParserProofs

inductive CaptureVariance where
  | invariant
  | out
  | input  -- `in` is a keyword; the negative polarity

/-- Variance composition mirroring `capturePosition`: invariant is absorbing,
    equal polarities stay positive, opposing polarities become negative. -/
def composeVariance : CaptureVariance → CaptureVariance → CaptureVariance
  | .invariant, _ => .invariant
  | _, .invariant => .invariant
  | .out, .out => .out
  | .input, .input => .out
  | .out, .input => .input
  | .input, .out => .input

/-- Invariant is absorbing on both sides. -/
theorem composeVariance_invariant_left (inner : CaptureVariance) :
    composeVariance .invariant inner = .invariant := by cases inner <;> rfl

theorem composeVariance_invariant_right (outer : CaptureVariance) :
    composeVariance outer .invariant = .invariant := by cases outer <;> rfl

/-- Double negative polarity composes back to positive. -/
theorem composeVariance_in_in :
    composeVariance .input .input = .out := rfl

/-- Composition is commutative. -/
theorem composeVariance_comm (a b : CaptureVariance) :
    composeVariance a b = composeVariance b a := by
  cases a <;> cases b <;> rfl

/-- Composition is associative, so nested projections compose unambiguously. -/
theorem composeVariance_assoc (a b c : CaptureVariance) :
    composeVariance (composeVariance a b) c = composeVariance a (composeVariance b c) := by
  cases a <;> cases b <;> cases c <;> rfl

/-- Positive positions are a left identity for composition. -/
theorem composeVariance_out_left (inner : CaptureVariance) :
    composeVariance .out inner = inner := by cases inner <;> rfl

/-- The negative polarity is an involution: composing with `in` twice is
    the identity. -/
theorem composeVariance_in_involution (a : CaptureVariance) :
    composeVariance .input (composeVariance .input a) = a := by
  cases a <;> rfl

end ParserProofs
