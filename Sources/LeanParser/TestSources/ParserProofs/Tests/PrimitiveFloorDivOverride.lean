import ParserProofs.SemaOverrideDispatch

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
example : decodeCandidate (encodeCandidate applicableUser) = applicableUser := by decide
example : decodeCandidate (encodeCandidate applicableStdlib) = applicableStdlib := by decide

-- A primitive receiver accepts an applicable user extension and rejects stdlib facts.
example : hasUserExtension true #[encodeCandidate applicableUser] = true := by decide
example : hasUserExtension true #[encodeCandidate applicableStdlib] = false := by decide

-- The primitive-receiver gate dominates even a user candidate.
example : hasUserExtension false #[encodeCandidate applicableUser] = false := by decide

-- Missing origin falls back to the root kotlin FQName bit.
example : hasUserExtension true #[encodeCandidate { applicableUser with originKnown := false }] = true := by decide
example : hasUserExtension true #[encodeCandidate { applicableStdlib with originKnown := false }] = false := by decide

-- Visibility and call-shape applicability are mandatory before origin classification.
example : hasUserExtension true #[encodeCandidate { applicableUser with accessible := false }] = false := by decide
example : hasUserExtension true #[encodeCandidate { applicableUser with callShapeMatches := false }] = false := by decide

-- A rejected stdlib candidate is skipped, while the first successful user candidate is decisive.
example : hasUserExtension true #[encodeCandidate applicableStdlib, encodeCandidate applicableUser] = true := by decide
example : hasUserExtension true #[encodeCandidate applicableUser, encodeCandidate applicableStdlib] = true := by decide

end ParserProofs.Tests.PrimitiveFloorDivOverride
