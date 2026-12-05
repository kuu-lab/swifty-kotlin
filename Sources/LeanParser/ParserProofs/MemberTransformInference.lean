namespace ParserProofs.MemberTransformInference

inductive Candidate where
  | flatMapSequenceNonNull
  | flatMapIterableNonNull
  | flatMapAny
  | firstNotNullNullableExpected
  | firstNotNullFallback
  deriving DecidableEq, Repr

def flatMapCandidateOrder (expectedUseful expectedSequence iterableAvailable sequenceAvailable : Bool) :
    List Candidate :=
  let sequenceCandidate := if sequenceAvailable then [.flatMapSequenceNonNull] else []
  let iterableCandidate := if iterableAvailable then [.flatMapIterableNonNull] else []
  let expectedCandidates :=
    if expectedSequence then sequenceCandidate ++ iterableCandidate
    else iterableCandidate ++ sequenceCandidate
  (if expectedUseful then expectedCandidates else []) ++ [.flatMapAny]

def firstNotNullCandidateOrder (expectedUseful : Bool) : List Candidate :=
  if expectedUseful then [.firstNotNullNullableExpected, .firstNotNullFallback]
  else [.firstNotNullFallback]

inductive AttemptAction where
  | accept
  | rollback
  deriving DecidableEq, Repr

def decideAttempt (emittedError isFallback : Bool) : AttemptAction :=
  if emittedError && !isFallback then .rollback else .accept

private def candidateCode : Candidate → Nat
  | .flatMapSequenceNonNull => 1
  | .flatMapIterableNonNull => 2
  | .flatMapAny => 3
  | .firstNotNullNullableExpected => 4
  | .firstNotNullFallback => 5

private def candidateCodeAt (candidates : List Candidate) (index : Nat) : Nat :=
  match candidates[index]? with
  | none => 0
  | some candidate => candidateCode candidate

def encodePlan (candidates : List Candidate) : UInt32 :=
  UInt32.ofNat (candidateCodeAt candidates 0 + 256 * candidateCodeAt candidates 1 +
    65536 * candidateCodeAt candidates 2)

def decide (operation : Nat) (expectedUseful expectedSequence iterableAvailable sequenceAvailable
    isFallback emittedError : Bool) : UInt32 :=
  match operation with
  | 0 => encodePlan (flatMapCandidateOrder expectedUseful expectedSequence iterableAvailable sequenceAvailable)
  | 1 => encodePlan (firstNotNullCandidateOrder expectedUseful)
  | 2 => if decideAttempt emittedError isFallback = .rollback then 1 else 0
  | _ => UInt32.ofNat 4294967295

theorem flat_map_sequence_expected_order :
    flatMapCandidateOrder true true true true =
      [.flatMapSequenceNonNull, .flatMapIterableNonNull, .flatMapAny] := by
  rfl

theorem flat_map_iterable_expected_order :
    flatMapCandidateOrder true false true true =
      [.flatMapIterableNonNull, .flatMapSequenceNonNull, .flatMapAny] := by
  rfl

theorem flat_map_any_expected_uses_fallback :
    flatMapCandidateOrder false true true true = [.flatMapAny] := by
  rfl

theorem flat_map_unavailable_expected_candidate_is_skipped :
    flatMapCandidateOrder true true false true = [.flatMapSequenceNonNull, .flatMapAny] := by
  rfl

theorem first_not_null_seed_is_nullable_and_precedes_fallback :
    firstNotNullCandidateOrder true = [.firstNotNullNullableExpected, .firstNotNullFallback] := by
  rfl

theorem first_not_null_uninformative_seed_uses_fallback :
    firstNotNullCandidateOrder false = [.firstNotNullFallback] := by
  rfl

theorem failed_expected_candidate_rolls_back : decideAttempt true false = .rollback := by
  rfl

theorem accepted_candidate_keeps_diagnostics : decideAttempt true true = .accept := by
  rfl

theorem successful_candidate_is_kept : decideAttempt false false = .accept := by
  rfl

end ParserProofs.MemberTransformInference
