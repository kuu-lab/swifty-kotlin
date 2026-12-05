set_option warningAsError true

namespace ParserProofs.ArraySourceBackedCandidates

structure Candidate where
  symbol : UInt64
  hasTypeParameters : Bool
  hasVararg : Bool
  isSuspend : Bool
  receiverType : UInt64
  contextReceiverTypes : Array UInt64
  parameterTypes : Array UInt64
  labelMatches : Bool
  deriving BEq, DecidableEq, Repr

structure Request where
  userCandidates : List Candidate
  sourceCandidates : List Candidate
  suppressMatchingCharArraySumOf : Bool
  deriving BEq, DecidableEq, Repr

def sameSignature (user source : Candidate) : Bool :=
  !user.hasTypeParameters &&
    !source.hasTypeParameters &&
    !user.hasVararg &&
    !source.hasVararg &&
    user.isSuspend == source.isSuspend &&
    user.receiverType == source.receiverType &&
    user.contextReceiverTypes == source.contextReceiverTypes &&
    user.parameterTypes == source.parameterTypes &&
    user.labelMatches

def isSuppressed (request : Request) (source : Candidate) : Bool :=
  request.userCandidates.any fun user =>
    user.symbol == source.symbol ||
      (request.suppressMatchingCharArraySumOf &&
        source.parameterTypes.size == 1 &&
        sameSignature user source)

def collect (request : Request) : List UInt64 :=
  request.userCandidates.map Candidate.symbol ++
    (request.sourceCandidates.filter fun source => !isSuppressed request source).map Candidate.symbol

theorem user_candidates_precede_sources (request : Request) :
    collect request =
      request.userCandidates.map Candidate.symbol ++
        (request.sourceCandidates.filter fun source => !isSuppressed request source).map Candidate.symbol := rfl

private def baseUser : Candidate :=
  { symbol := 1,
    hasTypeParameters := false,
    hasVararg := false,
    isSuspend := false,
    receiverType := 10,
    contextReceiverTypes := #[],
    parameterTypes := #[20],
    labelMatches := true }

private def baseSource : Candidate :=
  { baseUser with symbol := 2 }

private def singleRequest (user source : Candidate) (suppressMatchingCharArraySumOf : Bool) : Request :=
  { userCandidates := [user]
    sourceCandidates := [source]
    suppressMatchingCharArraySumOf := suppressMatchingCharArraySumOf }

theorem equal_char_array_sum_of_signature_suppresses_source :
    collect (singleRequest baseUser baseSource true) = [1] := by native_decide

theorem duplicate_symbol_is_suppressed_without_signature_matching :
    collect (singleRequest baseUser baseUser false) = [1] := by native_decide

theorem named_argument_mismatch_keeps_source :
    collect (singleRequest { baseUser with labelMatches := false } baseSource true) = [1, 2] := by native_decide

theorem vararg_user_candidate_keeps_source :
    collect (singleRequest { baseUser with hasVararg := true } baseSource true) = [1, 2] := by native_decide

theorem suspend_mismatch_keeps_source :
    collect (singleRequest { baseUser with isSuspend := true } baseSource true) = [1, 2] := by native_decide

theorem receiver_type_mismatch_keeps_source :
    collect (singleRequest { baseUser with receiverType := 11 } baseSource true) = [1, 2] := by native_decide

theorem parameter_type_mismatch_keeps_source :
    collect (singleRequest { baseUser with parameterTypes := #[21] } baseSource true) = [1, 2] := by native_decide

end ParserProofs.ArraySourceBackedCandidates
