/-! Pure member-selection and evaluation planning for JVM coroutine intrinsics. -/
namespace ParserProofs.JVMCoroutineMemberPlan

inductive MemberName where
  | startCoroutine
  | createCoroutine
  | context
  | resume
  | resumeWith
  | resumeWithException
  | getOrThrow
  | isSuccess
  | isFailure
  | exceptionOrNull
  | other
  deriving DecidableEq, Repr

inductive Lowering where
  | passThrough
  | startCoroutine
  | createCoroutine
  | unsupportedSuspendFunctionArity
  | continuationContext
  | continuationResume
  | continuationResumeWithException
  | resultGetOrThrow
  | resultIsSuccess
  | resultIsFailure
  | resultExceptionOrNull
  deriving DecidableEq, Repr

inductive ArgumentEvaluation where
  | none
  | allSupplied
  | single
  deriving DecidableEq, Repr

structure Input where
  member : MemberName
  argumentCount : Nat
  hasSuspendFunctionType : Bool
  suspendFunctionHasReceiver : Bool
  createCoroutineCalleeValid : Bool
  isContinuationReceiver : Bool
  isResultReceiver : Bool
  deriving Repr

structure Decision where
  lowering : Lowering
  evaluateReceiver : Bool
  argumentEvaluation : ArgumentEvaluation
  deriving DecidableEq, Repr

def decodeMemberName (bytes : List UInt8) : MemberName :=
  if bytes == "startCoroutine".toUTF8.toList then .startCoroutine
  else if bytes == "createCoroutine".toUTF8.toList then .createCoroutine
  else if bytes == "context".toUTF8.toList then .context
  else if bytes == "resume".toUTF8.toList then .resume
  else if bytes == "resumeWith".toUTF8.toList then .resumeWith
  else if bytes == "resumeWithException".toUTF8.toList then .resumeWithException
  else if bytes == "getOrThrow".toUTF8.toList then .getOrThrow
  else if bytes == "isSuccess".toUTF8.toList then .isSuccess
  else if bytes == "isFailure".toUTF8.toList then .isFailure
  else if bytes == "exceptionOrNull".toUTF8.toList then .exceptionOrNull
  else .other

def Lowering.tag : Lowering → UInt8
  | .passThrough => 0
  | .startCoroutine => 1
  | .createCoroutine => 2
  | .unsupportedSuspendFunctionArity => 3
  | .continuationContext => 4
  | .continuationResume => 5
  | .continuationResumeWithException => 6
  | .resultGetOrThrow => 7
  | .resultIsSuccess => 8
  | .resultIsFailure => 9
  | .resultExceptionOrNull => 10

def ArgumentEvaluation.tag : ArgumentEvaluation → UInt8
  | .none => 0
  | .allSupplied => 1
  | .single => 2

def expectedSuspendFunctionArguments (hasReceiver : Bool) : Nat :=
  if hasReceiver then 2 else 1

def passThrough : Decision :=
  ⟨.passThrough, false, .none⟩

def passThroughAfterReceiver : Decision :=
  ⟨.passThrough, true, .none⟩

/-- Selects lowering before any Kotlin receiver or argument expression is evaluated. -/
def decide (input : Input) : Decision :=
  if (input.member == .startCoroutine || input.member == .createCoroutine) && input.hasSuspendFunctionType then
    if input.member == .createCoroutine && !input.createCoroutineCalleeValid then
      passThrough
    else if input.argumentCount == expectedSuspendFunctionArguments input.suspendFunctionHasReceiver then
      ⟨if input.member == .startCoroutine then .startCoroutine else .createCoroutine, true, .allSupplied⟩
    else
      ⟨.unsupportedSuspendFunctionArity, true, .allSupplied⟩
  else if input.isContinuationReceiver && input.member == .context && input.argumentCount == 0 then
    ⟨.continuationContext, true, .none⟩
  else if input.isContinuationReceiver &&
      (input.member == .resume || input.member == .resumeWith || input.member == .resumeWithException) &&
      input.argumentCount == 1 then
    ⟨if input.member == .resumeWithException then .continuationResumeWithException else .continuationResume,
      true, .single⟩
  else if input.isResultReceiver && input.argumentCount == 0 then
    if input.member == .getOrThrow then
      ⟨.resultGetOrThrow, true, .none⟩
    else if input.member == .isSuccess then
      ⟨.resultIsSuccess, true, .none⟩
    else if input.member == .isFailure then
      ⟨.resultIsFailure, true, .none⟩
    else if input.member == .exceptionOrNull then
      ⟨.resultExceptionOrNull, true, .none⟩
    else
      passThroughAfterReceiver
  else
    passThrough

theorem lowering_tag_injective {left right : Lowering} (equal : left.tag = right.tag) : left = right := by
  cases left <;> cases right <;> simp_all [Lowering.tag]

theorem argument_evaluation_tag_injective {left right : ArgumentEvaluation} (equal : left.tag = right.tag) : left = right := by
  cases left <;> cases right <;> simp_all [ArgumentEvaluation.tag]

theorem invalid_create_coroutine_callee_passes_through
    (argumentCount : Nat) (hasReceiver isContinuation isResult : Bool) :
    decide {
      member := .createCoroutine
      argumentCount := argumentCount
      hasSuspendFunctionType := true
      suspendFunctionHasReceiver := hasReceiver
      createCoroutineCalleeValid := false
      isContinuationReceiver := isContinuation
      isResultReceiver := isResult
    } = passThrough := rfl

theorem start_coroutine_correct_arity_evaluates_receiver_and_all_supplied_arguments (input : Input)
    (hmember : input.member = .startCoroutine)
    (hsuspend : input.hasSuspendFunctionType = true)
    (hcount : input.argumentCount = expectedSuspendFunctionArguments input.suspendFunctionHasReceiver) :
    decide input = ⟨.startCoroutine, true, .allSupplied⟩ := by
  simp [decide, hmember, hsuspend, hcount]

theorem create_coroutine_correct_arity_evaluates_receiver_and_all_supplied_arguments (input : Input)
    (hmember : input.member = .createCoroutine)
    (hsuspend : input.hasSuspendFunctionType = true)
    (hvalid : input.createCoroutineCalleeValid = true)
    (hcount : input.argumentCount = expectedSuspendFunctionArguments input.suspendFunctionHasReceiver) :
    decide input = ⟨.createCoroutine, true, .allSupplied⟩ := by
  simp [decide, hmember, hsuspend, hvalid, hcount]

theorem wrong_suspend_function_arity_is_rejected_after_evaluating_supplied_values (input : Input)
    (hmember : input.member = .startCoroutine)
    (hsuspend : input.hasSuspendFunctionType = true)
    (hcount : input.argumentCount ≠ expectedSuspendFunctionArguments input.suspendFunctionHasReceiver) :
    decide input = ⟨.unsupportedSuspendFunctionArity, true, .allSupplied⟩ := by
  simp [decide, hmember, hsuspend, hcount]

theorem continuation_context_evaluates_only_receiver (input : Input)
    (hcontinuation : input.isContinuationReceiver = true)
    (hmember : input.member = .context)
    (hcount : input.argumentCount = 0) :
    decide input = ⟨.continuationContext, true, .none⟩ := by
  simp [decide, hcontinuation, hmember, hcount]

theorem unmatched_continuation_member_falls_through_to_result :
    decide {
      member := .getOrThrow
      argumentCount := 0
      hasSuspendFunctionType := false
      suspendFunctionHasReceiver := false
      createCoroutineCalleeValid := false
      isContinuationReceiver := true
      isResultReceiver := true
    } = ⟨.resultGetOrThrow, true, .none⟩ := rfl

theorem wrong_arity_continuation_resume_can_still_evaluate_unknown_result_member :
    decide {
      member := .resume
      argumentCount := 0
      hasSuspendFunctionType := false
      suspendFunctionHasReceiver := false
      createCoroutineCalleeValid := false
      isContinuationReceiver := true
      isResultReceiver := true
    } = passThroughAfterReceiver := rfl

theorem unknown_result_member_evaluates_receiver_before_passing_through (input : Input)
    (hresult : input.isResultReceiver = true)
    (hmember : input.member = .other)
    (hcount : input.argumentCount = 0) :
    decide input = passThroughAfterReceiver := by
  simp [decide, hresult, hmember, hcount, passThroughAfterReceiver]

theorem unknown_member_without_result_receiver_evaluates_nothing (input : Input)
    (hresult : input.isResultReceiver = false)
    (hmember : input.member = .other) :
    decide input = passThrough := by
  simp [decide, hresult, hmember, passThrough]

theorem continuation_resume_with_exception_evaluates_exactly_one_argument (input : Input)
    (hcontinuation : input.isContinuationReceiver = true)
    (hmember : input.member = .resumeWithException)
    (hcount : input.argumentCount = 1) :
    decide input = ⟨.continuationResumeWithException, true, .single⟩ := by
  simp [decide, hcontinuation, hmember, hcount]

theorem result_exception_or_null_evaluates_only_receiver (input : Input)
    (hresult : input.isResultReceiver = true)
    (hmember : input.member = .exceptionOrNull)
    (hcount : input.argumentCount = 0) :
    decide input = ⟨.resultExceptionOrNull, true, .none⟩ := by
  simp [decide, hresult, hmember, hcount]

theorem member_name_decoding_is_exact :
    decodeMemberName "startCoroutine".toUTF8.toList = .startCoroutine ∧
    decodeMemberName "createCoroutine".toUTF8.toList = .createCoroutine ∧
    decodeMemberName "context".toUTF8.toList = .context ∧
    decodeMemberName "resume".toUTF8.toList = .resume ∧
    decodeMemberName "resumeWith".toUTF8.toList = .resumeWith ∧
    decodeMemberName "resumeWithException".toUTF8.toList = .resumeWithException ∧
    decodeMemberName "getOrThrow".toUTF8.toList = .getOrThrow ∧
    decodeMemberName "isSuccess".toUTF8.toList = .isSuccess ∧
    decodeMemberName "isFailure".toUTF8.toList = .isFailure ∧
    decodeMemberName "exceptionOrNull".toUTF8.toList = .exceptionOrNull := by
  decide +kernel

end ParserProofs.JVMCoroutineMemberPlan
