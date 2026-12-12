import ParserProofs.RegularMemberCandidatePlan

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
