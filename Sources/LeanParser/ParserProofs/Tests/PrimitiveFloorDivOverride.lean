import ParserProofs.PrimitiveFloorDivOverride

namespace ParserProofs.Tests.PrimitiveFloorDivOverride

open ParserProofs.PrimitiveFloorDivOverride

private def applicableUser : CandidateFacts := {
  symbolFound := true
  accessible := true
  callShapeMatches := true
  originKnown := true
  originIsUser := true
  fqNameFirstIsKotlin := false
}

private def applicableStdlib : CandidateFacts := {
  applicableUser with
  originIsUser := false
  fqNameFirstIsKotlin := true
}

-- The packed word layout round-trips the user and stdlib representatives.
example : decodeCandidate (encodeCandidate applicableUser) = applicableUser := by native_decide
example : decodeCandidate (encodeCandidate applicableStdlib) = applicableStdlib := by native_decide

-- A primitive receiver accepts an applicable user extension and rejects stdlib facts.
example : hasUserExtension true #[encodeCandidate applicableUser] = true := by native_decide
example : hasUserExtension true #[encodeCandidate applicableStdlib] = false := by native_decide

-- The primitive-receiver gate dominates even a user candidate.
example : hasUserExtension false #[encodeCandidate applicableUser] = false := by native_decide

-- Missing origin falls back to the root kotlin FQName bit.
example : hasUserExtension true #[encodeCandidate { applicableUser with originKnown := false }] = true := by native_decide
example : hasUserExtension true #[encodeCandidate { applicableStdlib with originKnown := false }] = false := by native_decide

-- Visibility and call-shape applicability are mandatory before origin classification.
example : hasUserExtension true #[encodeCandidate { applicableUser with accessible := false }] = false := by native_decide
example : hasUserExtension true #[encodeCandidate { applicableUser with callShapeMatches := false }] = false := by native_decide

-- A rejected stdlib candidate is skipped, while the first successful user candidate is decisive.
example : hasUserExtension true #[encodeCandidate applicableStdlib, encodeCandidate applicableUser] = true := by native_decide
example : hasUserExtension true #[encodeCandidate applicableUser, encodeCandidate applicableStdlib] = true := by native_decide

end ParserProofs.Tests.PrimitiveFloorDivOverride
