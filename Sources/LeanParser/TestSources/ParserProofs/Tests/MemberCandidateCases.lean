import ParserProofs.Runtime.ClassMemberLookupRuntime
import ParserProofs.NullableAnyExtensionFallback
import SemaProofs.MemberCallCandidatePlans
import ParserProofs.Runtime.MemberCallToCandidate

section

/- Original test module: MemberApplicabilityCases. -/

section

/-! ## MemberApplicabilityScope -/

namespace ParserProofs.Tests.MemberApplicabilityScope

open ParserProofs.MemberApplicabilityScope

-- The transport preserves candidate order, flag decoding, mask width and remainder.
private def wireA : CandidateFacts := ⟨10, true, false, false, true, true, [3]⟩
private def wireB : CandidateFacts := ⟨20, false, true, true, false, false, [5]⟩

#guard decide (Runtime.MemberApplicabilityScope.parseCandidates [99] 2 0 = some ([], [99]))
#guard decide (Runtime.MemberApplicabilityScope.parseCandidates [10, 25, 3, 20, 6, 5, 99] 1 2 =
  some ([wireA, wireB], [99]))
#guard decide (Runtime.MemberApplicabilityScope.parseCandidates [10, 25, 3, 5, 99] 2 1 =
  some ([{ wireA with receiverMask := [3, 5] }], [99]))
#guard decide (Runtime.MemberApplicabilityScope.parseCandidates [10, 25, 99] 0 1 =
  some ([{ wireA with receiverMask := [] }], [99]))
#guard decide (Runtime.MemberApplicabilityScope.parseCandidates [10] 0 1 = none)
#guard decide (Runtime.MemberApplicabilityScope.parseCandidates [10, 25, 3] 2 1 = none)
#guard decide (Runtime.MemberApplicabilityScope.parseCandidates [10, 25, 3, 20] 1 2 = none)
#guard decide (Runtime.MemberApplicabilityScope.parseSeedInput [2, 1, 10, 25, 3, 1, 20, 6, 5] =
  some (2, [wireA], [wireB]))
#guard decide (Runtime.MemberApplicabilityScope.parseSeedInput [2, 1, 10, 25, 3, 1, 20, 6, 5, 99] = none)
#guard decide (Runtime.MemberApplicabilityScope.parseRetryInput [2, 1, 10, 25, 3, 1, 99] =
  some (2, [wireA], [99]))
#guard decide (Runtime.MemberApplicabilityScope.parseRetryInput [2, 1, 10, 25, 3, 1, 99, 88] = none)

private def member (symbol : Nat) (mask : Nat) : CandidateFacts :=
  ⟨symbol, true, false, false, true, true, [mask]⟩

example : seedPlan 2 [] [member 10 1] =
    probingPlan [10] 0 [] := by decide

example :
    let original := [member 20 2]
    seedPlan 2 original [] = probingPlan [20] 1 [] := by
  decide

example :
    let state := ⟨[1, 2], [3], [4]⟩
    afterProbePlan .deferred state = finalPlan [3] [4] [] := by
  decide

example :
    retryAdmission 0 kindFunction 0 1 = true ∧
      retryAdmission 0 kindConstructor 0 1 = true ∧
      retryAdmission 1 kindFunction 0 1 = false ∧
      retryAdmission 0 kindFunction 1 1 = false ∧
      retryAdmission 0 kindFunction 0 0 = false := by
  decide

end ParserProofs.Tests.MemberApplicabilityScope

end

section

/-! ## NullableAnyExtensionFallback -/

namespace ParserProofs.Tests.NullableAnyExtensionFallback

open ParserProofs.NullableAnyExtensionFallback

example : selectResult eligibleToString = .stringResult := by decide
example : selectResult { eligibleToString with memberName := .hashCode } = .intResult := by decide
example : selectResult { eligibleToString with isClassNameReceiver := true } = .noFallback := by decide
example : selectResult { eligibleToString with safeCall := true } = .noFallback := by decide
example : selectResult { eligibleToString with hasArguments := true } = .noFallback := by decide
example : selectResult { eligibleToString with hasExplicitTypeArguments := true } = .noFallback := by decide
example : selectResult { eligibleToString with isExplicitCall := false } = .noFallback := by decide
example : selectResult { eligibleToString with hasInvisibleCandidates := true } = .noFallback := by decide
example : selectResult { eligibleToString with receiverNullable := false } = .noFallback := by decide
example : selectResult { eligibleToString with hasApplicableNullableExtension := true } = .noFallback := by decide
example : selectResult { eligibleToString with memberName := .other } = .noFallback := by decide

end ParserProofs.Tests.NullableAnyExtensionFallback

end

end

section

/- Original test module: MemberCallBinding. -/

open ParserProofs.MemberCallBinding

private def diamondSupertypes (owner : UInt64) : List UInt64 :=
  if owner == 1 then [2, 3]
  else if owner == 2 then [4]
  else if owner == 3 then [4]
  else []

private def memberCandidate (symbol owner : UInt64) (imported : Bool) : Candidate :=
  { symbol, owner := some owner, imported }

private def extensionCandidate (symbol : UInt64) (imported : Bool)
    (arityMatches subtypeMatches nominalMatches : Bool) : Candidate :=
  { symbol, owner := none, imported, isExtension := true,
    extensionArityMatches := arityMatches,
    extensionSubtypeMatches := subtypeMatches,
    extensionNominalMatches := nominalMatches }

example : bfsOwners diamondSupertypes 1 4 = [1, 2, 3, 4] := by native_decide

example :
    (selectFirstCompatible
      (availableCandidates
        (bfsOwners diamondSupertypes 1 4)
        false false 0
        [memberCandidate 90 4 false])
      (fun _ => true)).map Candidate.symbol = some 90 := by
  native_decide

example :
    (selectFirstCompatible
      (availableCandidates [1] false false 0
        [memberCandidate 30 1 false,
          extensionCandidate 40 true true true false])
      (fun _ => true)).map Candidate.symbol = some 30 := by
  native_decide

example :
    (selectFirstCompatible
      (availableCandidates [1] true false 0
        [memberCandidate 30 1 false,
          extensionCandidate 40 true true true false])
      (fun _ => true)).map Candidate.symbol = some 40 := by
  native_decide

example :
    (selectFirstCompatible
      (availableCandidates [] true true 0
        [extensionCandidate 12 false true false true])
      (fun _ => true)).map Candidate.symbol = some 12 := by
  decide +kernel

example :
    availableCandidates [] true false 0
      [extensionCandidate 12 false true false true] = [] := by
  decide +kernel

example :
    (selectFirstCompatible
      (availableCandidates [1] false false 1
        [memberCandidate 4 1 true,
          memberCandidate 8 1 true,
          memberCandidate 2 1 false])
      (fun symbol => symbol == 8 || symbol == 2)).map Candidate.symbol = some 8 := by
  native_decide

end

section

/- Original test module: RegularMemberCandidatePlan. -/

set_option warningAsError true

namespace ParserProofs.Tests.RegularMemberCandidatePlan

open ParserProofs.RegularMemberCandidatePlan

private def mapCandidate : CandidateFacts :=
  { isFunction := true
    isSourceBacked := true
    hasMutableMapReceiver := false
    hasFloatingRangeParameter := false }

private def mutableMapCandidate : CandidateFacts :=
  { isFunction := true
    isSourceBacked := true
    hasMutableMapReceiver := true
    hasFloatingRangeParameter := false }

private def floatingRangeCandidate : CandidateFacts :=
  { isFunction := true
    isSourceBacked := true
    hasMutableMapReceiver := false
    hasFloatingRangeParameter := true }

private def syntheticFloatingRangeCandidate : CandidateFacts :=
  { isFunction := true
    isSourceBacked := false
    hasMutableMapReceiver := false
    hasFloatingRangeParameter := true }

private def ordinaryCandidate : CandidateFacts :=
  { isFunction := true
    isSourceBacked := true
    hasMutableMapReceiver := false
    hasFloatingRangeParameter := false }

example : plan {
    adjustment := .withDefault
    receiverIsMutableMap := true
    floatingPointRangeArguments := []
    candidates := [0, 1, 2]
    genericRangeCandidates := []
    candidateFacts := [mapCandidate, mutableMapCandidate, mutableMapCandidate]
  } = [1, 2] := by native_decide

example : plan {
    adjustment := .withDefault
    receiverIsMutableMap := true
    floatingPointRangeArguments := []
    candidates := [0, 0]
    genericRangeCandidates := []
    candidateFacts := [mapCandidate]
  } = [0, 0] := by native_decide

example : plan {
    adjustment := .withDefault
    receiverIsMutableMap := false
    floatingPointRangeArguments := []
    candidates := [0, 1]
    genericRangeCandidates := []
    candidateFacts := [mapCandidate, mutableMapCandidate]
  } = [0, 1] := by native_decide

example : plan {
    adjustment := .coerceIn
    receiverIsMutableMap := false
    floatingPointRangeArguments := [false]
    candidates := [0, 1, 2]
    genericRangeCandidates := []
    candidateFacts := [floatingRangeCandidate, ordinaryCandidate, syntheticFloatingRangeCandidate]
  } = [1] := by native_decide

example : plan {
    adjustment := .coerceIn
    receiverIsMutableMap := false
    floatingPointRangeArguments := [false, true]
    candidates := [0, 0]
    genericRangeCandidates := [0, 1, 2, 1]
    candidateFacts := [
      floatingRangeCandidate,
      floatingRangeCandidate,
      syntheticFloatingRangeCandidate
    ]
  } = [0, 0, 1, 1] := by native_decide

example : plan {
    adjustment := .coerceIn
    receiverIsMutableMap := false
    floatingPointRangeArguments := [true]
    candidates := []
    genericRangeCandidates := []
    candidateFacts := []
  } = [] := by native_decide

example : plan {
    adjustment := .unchanged
    receiverIsMutableMap := true
    floatingPointRangeArguments := [true]
    candidates := [1, 0, 1]
    genericRangeCandidates := [2]
    candidateFacts := [mapCandidate, mutableMapCandidate, floatingRangeCandidate]
  } = [1, 0, 1] := by native_decide

end ParserProofs.Tests.RegularMemberCandidatePlan

end

section

namespace ParserProofs.Tests.StaticMethodTierWire

open ParserProofs.Runtime.StaticMethodTier

private def visibility (words : Array UInt64) : UInt64 × Array UInt64 :=
  let result := run ⟨words, 1⟩
  (result.valid, result.words)

#guard visibility #[0] == (1, #[0])
#guard visibility #[4, 1, 0, 1, 0] == (1, #[2, 2, 0, 2])
#guard visibility #[4, 1, 2, 1, 2] == (1, #[1, 1])
#guard visibility #[3, 0, 1, 3] == (0, #[])
#guard visibility #[3, 3, 2, 0] == (0, #[])
#guard visibility #[2, 0, 1, 2] == (0, #[])
#guard visibility #[2, 1] == (0, #[])
#guard visibility #[1, 0xFFFFFFFFFFFFFFFF] == (0, #[])
#guard visibility #[] == (0, #[])
#guard visibility (#[512] ++ Array.replicate 511 0 ++ #[2]) == (1, #[1, 511])

end ParserProofs.Tests.StaticMethodTierWire

end
