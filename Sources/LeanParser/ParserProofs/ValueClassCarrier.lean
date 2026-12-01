namespace ParserProofs

inductive CarrierChoice where
  | eraseUnderlying
  | nullableReferenceUnderlying
  | keepBoxed
  deriving DecidableEq, Repr

def carrierStep (nullable underlyingIsReference underlyingIsNullable : Bool) : CarrierChoice :=
  if !nullable then .eraseUnderlying
  else if underlyingIsReference && !underlyingIsNullable then .nullableReferenceUnderlying
  else .keepBoxed

theorem erase_only_for_nonnullable (nullable underlyingIsReference underlyingIsNullable : Bool) :
    carrierStep nullable underlyingIsReference underlyingIsNullable = .eraseUnderlying → nullable = false := by
  revert nullable underlyingIsReference underlyingIsNullable
  decide

theorem nullable_choice_is_reference_backed (underlyingIsNullable : Bool) :
    carrierStep true true underlyingIsNullable = .nullableReferenceUnderlying → underlyingIsNullable = false := by
  revert underlyingIsNullable
  decide

theorem boxed_means_no_safe_carrier (nullable underlyingIsReference underlyingIsNullable : Bool) :
    carrierStep nullable underlyingIsReference underlyingIsNullable = .keepBoxed →
    nullable = true ∨ underlyingIsReference = false ∨ underlyingIsNullable = true := by
  revert nullable underlyingIsReference underlyingIsNullable
  decide

end ParserProofs
