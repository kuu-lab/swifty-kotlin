-- KUU-4896: least-upper-bound nullability reapplication. After the non-null
-- lub is computed, the result is wrapped nullable exactly when some input was
-- nullable-capable and the base does not already carry nullability through
-- its own type-parameter capability. The proof fragment pins down where the
-- decision is exact: a marked-nullable input always forces the wrap, no
-- nullable input never does, and only the unmarked-capable case defers to the
-- base's own capability (an approximation boundary documented in the proof).

namespace ParserProofs

/-- Whether the lub result is wrapped nullable. -/
inductive LubWrap where
  | plain
  | wrapped
  deriving DecidableEq

/-- The reapplication decision.
    - `anyMarked`: some input is explicitly `.nullable`.
    - `anyCapable`: some input is null-capable through a type parameter.
    - `baseCapable`: the computed non-null base is itself null-capable. -/
def lubWrapDecision (anyMarked anyCapable baseCapable : Bool) : LubWrap :=
  if !anyMarked && !anyCapable then
    .plain
  else if !anyMarked && baseCapable then
    .plain
  else
    .wrapped

/-- No nullable input of either kind: the lub stays non-null — exact. -/
theorem no_nullable_input_no_wrap (baseCapable : Bool) :
    lubWrapDecision false false baseCapable = .plain := by
  cases baseCapable <;> rfl

/-- A marked-nullable input always wraps, regardless of capability — exact. -/
theorem marked_nullable_always_wraps (anyCapable baseCapable : Bool) :
    lubWrapDecision true anyCapable baseCapable = .wrapped := by
  cases anyCapable <;> cases baseCapable <;> rfl

/-- The approximation boundary: capability-only inputs wrap exactly when the
    base cannot already hold null. -/
theorem capable_input_defers_to_base (baseCapable : Bool) :
    lubWrapDecision false true baseCapable =
      (if baseCapable then .plain else .wrapped) := by
  cases baseCapable <;> rfl

/-- Wrapping never happens without either kind of nullable input. -/
theorem wrap_requires_nullable_input (anyMarked anyCapable baseCapable : Bool)
    (h : lubWrapDecision anyMarked anyCapable baseCapable = .wrapped) :
    anyMarked || anyCapable := by
  cases anyMarked <;> cases anyCapable <;> cases baseCapable <;>
    simp [lubWrapDecision] at h ⊢

end ParserProofs
