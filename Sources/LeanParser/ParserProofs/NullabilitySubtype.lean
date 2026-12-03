-- KUU-4895: the nullability subtyping lattice. Non-null may widen to
-- nullable, platform types are flexible in both directions, and the reverse
-- narrowing from nullable to non-null is the single rejected pair — the
-- direction that would require a non-null witness the type system does not
-- have. (Nothing vs Nothing? are distinguished upstream: they carry distinct
-- nullabilities, so this lattice keeps them apart.)

namespace ParserProofs

inductive Nullability where
  | nonNull
  | nullable
  | platformType
  deriving DecidableEq

/-- The nullability subtyping relation, mirroring
    `TypeSystem.nullabilitySubtype`. -/
def nullabilitySubtype : Nullability → Nullability → Bool
  | lhs, rhs =>
      if lhs == rhs then true
      else if lhs == .nonNull && rhs == .nullable then true
      else if lhs == .platformType then true
      else if rhs == .platformType then true
      else false

/-- Reflexivity: every nullability is its own subtype. -/
theorem nullabilitySubtype_refl (n : Nullability) :
    nullabilitySubtype n n = true := by
  cases n <;> rfl

/-- Non-null widens to nullable. -/
theorem nonnull_widens_to_nullable :
    nullabilitySubtype .nonNull .nullable = true := rfl

/-- Nullable does NOT narrow to non-null: the reverse direction requires a
    non-null witness and is the unique rejected pair. -/
theorem nullable_not_subtype_of_nonnull :
    nullabilitySubtype .nullable .nonNull = false := rfl

/-- The rejected pair is unique: every other combination is accepted. -/
theorem only_nullable_to_nonnull_rejected (lhs rhs : Nullability) :
    nullabilitySubtype lhs rhs = false → lhs = .nullable ∧ rhs = .nonNull := by
  cases lhs <;> cases rhs <;> simp [nullabilitySubtype] <;> intro h <;> cases h

/-- Platform types are flexible as a source. -/
theorem platform_source_accepted (rhs : Nullability) :
    nullabilitySubtype .platformType rhs = true := by
  cases rhs <;> rfl

/-- Platform types are flexible as a target. -/
theorem platform_target_accepted (lhs : Nullability) :
    nullabilitySubtype lhs .platformType = true := by
  cases lhs <;> rfl

end ParserProofs
