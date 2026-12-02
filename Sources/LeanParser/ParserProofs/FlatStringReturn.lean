-- KUU-4919: restoring a FlatString return value into its result slot.
-- The runtime returns the four aggregate fields; the value is stored either
-- as the aggregate itself (when the result type is the string aggregate) or
-- bridged back to the raw runtime representation.

namespace ParserProofs

inductive RestoreMode where
  | aggregate
  | bridged
  | failure

/-- The storage decision for a flat-string return value: the aggregate is
    stored directly when the result type is the string aggregate; otherwise
    it must be bridged, which fails when no bridge exists for the type. -/
def restoreMode (resultIsAggregate bridgeable : Bool) : RestoreMode :=
  if resultIsAggregate then .aggregate
  else if bridgeable then .bridged
  else .failure

/-- The decision is deterministic and total: every input maps to exactly one mode. -/
theorem restoreMode_total (resultIsAggregate bridgeable : Bool) :
    restoreMode resultIsAggregate bridgeable = .aggregate ∨
    restoreMode resultIsAggregate bridgeable = .bridged ∨
    restoreMode resultIsAggregate bridgeable = .failure := by
  cases resultIsAggregate <;> cases bridgeable <;> simp [restoreMode]

/-- The aggregate is used directly exactly when the result type is the aggregate. -/
theorem restoreMode_aggregate_iff (resultIsAggregate bridgeable : Bool) :
    restoreMode resultIsAggregate bridgeable = .aggregate ↔ resultIsAggregate = true := by
  cases resultIsAggregate <;> cases bridgeable <;> simp [restoreMode]

/-- Bridging is only needed for non-aggregate results, and failure only when
    neither direct storage nor a bridge is available. -/
theorem restoreMode_failure_iff (resultIsAggregate bridgeable : Bool) :
    restoreMode resultIsAggregate bridgeable = .failure ↔
      resultIsAggregate = false ∧ bridgeable = false := by
  cases resultIsAggregate <;> cases bridgeable <;> simp [restoreMode]

end ParserProofs
