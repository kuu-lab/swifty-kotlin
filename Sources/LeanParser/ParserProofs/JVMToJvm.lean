set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.JVMAtomicMethod

inductive Carrier where
  | unit | boolean | int | long | object
  deriving DecidableEq

structure Method where
  name : String
  parameters : List Carrier
  result : Carrier
  deriving DecidableEq

private def referenceOwner : String := "java/util/concurrent/atomic/AtomicReference"
private def intArrayOwner : String := "java/util/concurrent/atomic/AtomicIntegerArray"
private def longArrayOwner : String := "java/util/concurrent/atomic/AtomicLongArray"

private def referenceMethod (member : String) : Option Method :=
  match member with
  | "load" | "get" => some ⟨"get", [], .object⟩
  | "store" | "set" => some ⟨"set", [.object], .unit⟩
  | "exchange" | "getAndSet" => some ⟨"getAndSet", [.object], .object⟩
  | "compareAndSet" => some ⟨"compareAndSet", [.object, .object], .boolean⟩
  | "compareAndExchange" => some ⟨"compareAndExchange", [.object, .object], .object⟩
  | _ => none

private def arrayMethod (element : Carrier) (member : String) (java8 : Bool) : Option Method :=
  match member with
  | "loadAt" => some ⟨"get", [.int], element⟩
  | "storeAt" => some ⟨"set", [.int, element], .unit⟩
  | "exchangeAt" => some ⟨"getAndSet", [.int, element], element⟩
  | "compareAndSetAt" => some ⟨"compareAndSet", [.int, element, element], .boolean⟩
  | "compareAndExchangeAt" =>
      if java8 then none else some ⟨"compareAndExchange", [.int, element, element], element⟩
  | "fetchAndAddAt" => some ⟨"getAndAdd", [.int, element], element⟩
  | "addAndFetchAt" => some ⟨"addAndGet", [.int, element], element⟩
  | "fetchAndIncrementAt" => some ⟨"getAndIncrement", [.int], element⟩
  | "incrementAndFetchAt" => some ⟨"incrementAndGet", [.int], element⟩
  | "fetchAndDecrementAt" => some ⟨"getAndDecrement", [.int], element⟩
  | "decrementAndFetchAt" => some ⟨"decrementAndGet", [.int], element⟩
  | _ => none

private def candidate (owner member : String) (ownerIsCalleeParent isUserDeclaration java8 : Bool) :
    Option Method :=
  if ownerIsCalleeParent then
    if owner = referenceOwner then referenceMethod member else none
  else if isUserDeclaration then none
  else if owner = intArrayOwner then arrayMethod .int member java8
  else if owner = longArrayOwner then arrayMethod .long member java8
  else none

def plan (owner member : String)
    (ownerIsCalleeParent isUserDeclaration java8 hasLabels hasSpread : Bool)
    (arity : Nat) : Option Method :=
  if hasLabels || hasSpread then none
  else match candidate owner member ownerIsCalleeParent isUserDeclaration java8 with
    | none => none
    | some method => if method.parameters.length = arity then some method else none

theorem plan_accepts_only_matching_arity
    {owner member : String} {parent user java8 labels spread : Bool} {arity : Nat} {method : Method}
    (accepted : plan owner member parent user java8 labels spread arity = some method) :
    method.parameters.length = arity := by
  unfold plan at accepted
  split at accepted
  · contradiction
  · split at accepted
    · contradiction
    ·
      split at accepted
      · rename_i h
        cases accepted
        exact h
      · contradiction

theorem plan_rejects_labels (owner member : String) (parent user java8 spread : Bool) (arity : Nat) :
    plan owner member parent user java8 true spread arity = none := by
  simp [plan]

theorem plan_rejects_spread (owner member : String) (parent user java8 labels : Bool) (arity : Nat) :
    plan owner member parent user java8 labels true arity = none := by
  simp [plan]

theorem plan_rejects_user_array_member (owner member : String) (java8 labels spread : Bool) (arity : Nat) :
    plan owner member false true java8 labels spread arity = none := by
  cases labels <;> cases spread <;> rfl

theorem plan_excludes_java8_array_compare_and_exchange
    (owner : String) (user labels spread : Bool) (arity : Nat) :
    plan owner "compareAndExchangeAt" false user true labels spread arity = none := by
  have blocked : candidate owner "compareAndExchangeAt" false user true = none := by
    cases user
    · by_cases ints : owner = intArrayOwner
      · simp [candidate, ints, arrayMethod]
      · by_cases longs : owner = longArrayOwner <;> simp [candidate, ints, longs, arrayMethod]
    · rfl
  simp [plan, blocked]

end ParserProofs.JVMAtomicMethod
end

section
namespace ParserProofs.JVMCharSequenceInterop

structure SupertypeNode where
  isCharSequence : Bool
  parents : Array Nat

def inheritsCharSequence (graph : Array SupertypeNode) : Bool := Id.run do
  let mut pending := #[0]
  let mut visited := (Array.replicate graph.size false).setIfInBounds 0 true
  for index in [:graph.size] do
    let some node := pending[index]? >>= (fun id => graph[id]?) | break
    for parent in node.parents do
      if (graph[parent]?.map (·.isCharSequence)).getD false then return true
      if visited[parent]? == some false then
        visited := visited.setIfInBounds parent true
        pending := pending.push parent
  return false

inductive ResultKind where
  | other | int | char
  deriving BEq

structure Candidate where
  nameMatches : Bool
  parameterCount : Nat
  firstParameterIsInt : Bool
  result : ResultKind
  isAbstract : Bool
  signature : Nat

def matchesGet (candidate : Candidate) : Bool :=
  candidate.nameMatches && candidate.parameterCount == 1 &&
    candidate.firstParameterIsInt && candidate.result == .char

def matchesLength (candidate : Candidate) : Bool :=
  candidate.nameMatches && candidate.parameterCount == 0 && candidate.result == .int

def select (eligible : Candidate → Bool) (isInterface : Bool) (occupied : Nat → Bool)
    (candidates : List Candidate) : Option Nat := do
  let index ← candidates.findIdx? eligible
  let target ← candidates[index]?
  if (isInterface && target.isAbstract) || occupied target.signature then none else some index

structure Plan where
  charAt : Option Nat := none
  length : Option Nat := none
  deriving DecidableEq

def plan (graph : Array SupertypeNode) (isInterface : Bool) (occupied : Nat → Bool)
    (methods properties : List Candidate) : Plan :=
  if inheritsCharSequence graph then
    ⟨select matchesGet isInterface occupied methods, select matchesLength isInterface occupied properties⟩
  else {}

theorem plan_without_inheritance (graph : Array SupertypeNode) (isInterface : Bool)
    (occupied : Nat → Bool) (methods properties : List Candidate)
    (unrelated : inheritsCharSequence graph = false) :
    plan graph isInterface occupied methods properties = {} := by
  simp [plan, unrelated]

theorem select_first_match (eligible : Candidate → Bool) (isInterface : Bool) (occupied : Nat → Bool)
    (first : Candidate) (rest : List Candidate) (matched : eligible first = true) :
    select eligible isInterface occupied (first :: rest) =
      (if (isInterface && first.isAbstract) || occupied first.signature then none else some 0) := by
  simp [select, List.findIdx?_cons, matched]

theorem select_abstract_interface (eligible : Candidate → Bool) (occupied : Nat → Bool)
    (first : Candidate) (rest : List Candidate) (matched : eligible first = true)
    (abstractTarget : first.isAbstract = true) :
    select eligible true occupied (first :: rest) = none := by
  rw [select_first_match _ _ _ _ _ matched]
  simp [abstractTarget]

theorem select_occupied (eligible : Candidate → Bool) (isInterface : Bool) (occupied : Nat → Bool)
    (first : Candidate) (rest : List Candidate) (matched : eligible first = true)
    (duplicate : occupied first.signature = true) :
    select eligible isInterface occupied (first :: rest) = none := by
  rw [select_first_match _ _ _ _ _ matched]
  simp [duplicate]

end ParserProofs.JVMCharSequenceInterop
end

section
namespace ParserProofs.JVMClassfileAccess

def utf8 (text : String) : List UInt8 := text.toUTF8.data.toList

def prefixed (bytes pre : List UInt8) : Bool := bytes.take pre.length == pre
def suffixed (bytes suffix : List UInt8) : Bool :=
  bytes.length >= suffix.length && bytes.drop (bytes.length - suffix.length) == suffix

structure AccessFacts where
  access : Nat
  hasKotlinMetadata : Bool
  hasMetroAnnotation : Bool
  owner : List UInt8
  name : List UInt8
  descriptor : List UInt8

def isDefaultArgumentMethod (facts : AccessFacts) : Bool :=
  facts.access &&& 0x1009 == 0x1009 && suffixed facts.name (utf8 "$default")

def isSyntheticConstructor (facts : AccessFacts) : Bool :=
  facts.hasKotlinMetadata && facts.access &&& 0x1001 == 0x1001 && facts.name == utf8 "<init>" &&
    suffixed facts.descriptor (utf8 "Lkotlin/jvm/internal/DefaultConstructorMarker;)V")

def isValueAdapter (facts : AccessFacts) : Bool :=
  facts.hasKotlinMetadata && [utf8 "box-impl", utf8 "unbox-impl", utf8 "constructor-impl"].contains facts.name

def isReifiedGlanceAction (facts : AccessFacts) : Bool :=
  facts.hasKotlinMetadata && facts.owner == utf8 "androidx/glance/action/StartActivityActionKt" &&
    facts.name == utf8 "actionStartActivity" &&
    facts.descriptor == utf8 "(Landroidx/glance/action/ActionParameters;)Landroidx/glance/action/Action;"

def isReifiedWorkBuilder (facts : AccessFacts) : Bool :=
  facts.hasKotlinMetadata && facts.owner == utf8 "androidx/work/OneTimeWorkRequestKt" &&
    facts.name == utf8 "OneTimeWorkRequestBuilder" &&
    facts.descriptor == utf8 "()Landroidx/work/OneTimeWorkRequest$Builder;"

def isReifiedContextService (facts : AccessFacts) : Bool :=
  facts.hasKotlinMetadata && facts.access &&& 0x1009 == 0x1009 &&
    facts.owner == utf8 "androidx/core/content/ContextKt" && facts.name == utf8 "getSystemService" &&
    facts.descriptor == utf8 "(Landroid/content/Context;)Ljava/lang/Object;"

def isReifiedActivityViewModel (facts : AccessFacts) : Bool :=
  facts.hasKotlinMetadata && facts.access &&& 0x1009 == 0x1009 &&
    facts.owner == utf8 "androidx/activity/ActivityViewModelLazyKt" && facts.name == utf8 "viewModels" &&
    facts.descriptor == utf8 "(Landroidx/activity/ComponentActivity;Lkotlin/jvm/functions/Function0;)Lkotlin/Lazy;"

def isReifiedHiltViewModel (facts : AccessFacts) : Bool :=
  facts.hasKotlinMetadata && facts.access &&& 0x1009 == 0x1009 &&
    facts.owner == utf8 "androidx/hilt/navigation/compose/HiltViewModelKt" && facts.name == utf8 "hiltViewModel" &&
    facts.descriptor == utf8 "(Landroidx/lifecycle/ViewModelStoreOwner;Landroidx/compose/runtime/Composer;II)Landroidx/lifecycle/ViewModel;"

def isKotlinMetadataSynthetic (facts : AccessFacts) : Bool :=
  facts.hasKotlinMetadata && facts.access &&& 0x1000 != 0 && facts.access &&& 0x0040 == 0 &&
    !isDefaultArgumentMethod facts && !isValueAdapter facts && !isSyntheticConstructor facts &&
    !isReifiedGlanceAction facts && !isReifiedWorkBuilder facts

def isMetroAccessorWith (facts : AccessFacts) (providesAnnotation : Bool) : Bool :=
  facts.hasMetroAnnotation &&
    (((providesAnnotation || facts.name == utf8 "<init>") && facts.access &&& 0x0002 != 0) ||
      (facts.access &&& 0x1009 == 0x1009 && prefixed facts.name (utf8 "access$")))

def isPackageConstructor (facts : AccessFacts) : Bool :=
  facts.name == utf8 "<init>" && facts.access &&& 0x0007 == 0

def isPackagePrivate (facts : AccessFacts) : Bool :=
  !facts.hasKotlinMetadata && facts.access &&& 0x0007 == 0

def includeWith (facts : AccessFacts) (providesAnnotation : Bool) : Bool :=
  (isMetroAccessorWith facts providesAnnotation ||
    ((facts.access &&& 0x0005 != 0 || isPackageConstructor facts || isPackagePrivate facts) &&
      (facts.access &&& 0x1040 == 0 || facts.access &&& 0x0040 != 0 || facts.hasKotlinMetadata ||
        isDefaultArgumentMethod facts || isValueAdapter facts || isSyntheticConstructor facts ||
        isReifiedGlanceAction facts || isReifiedWorkBuilder facts || isReifiedContextService facts ||
        isReifiedActivityViewModel facts || isReifiedHiltViewModel facts))) &&
    facts.name != utf8 "<clinit>"

def bit (condition : Bool) (position : Nat) : Nat := if condition then 2 ^ position else 0

def decisionBits (facts : AccessFacts) : Nat :=
  bit (isDefaultArgumentMethod facts) 0 +
  bit (isSyntheticConstructor facts) 1 +
  bit (isValueAdapter facts) 2 +
  bit (isReifiedGlanceAction facts) 3 +
  bit (isReifiedWorkBuilder facts) 4 +
  bit (isReifiedContextService facts) 5 +
  bit (isReifiedActivityViewModel facts) 6 +
  bit (isReifiedHiltViewModel facts) 7 +
  bit (isKotlinMetadataSynthetic facts) 8 +
  bit (isMetroAccessorWith facts false) 9 +
  bit (isMetroAccessorWith facts true) 10 +
  bit (isPackageConstructor facts) 11 +
  bit (isPackagePrivate facts) 12 +
  bit (includeWith facts false) 13 +
  bit (includeWith facts true) 14

def facts (access : Nat) (kotlin metro : Bool) (owner name descriptor : String) : AccessFacts :=
  ⟨access, kotlin, metro, utf8 owner, utf8 name, utf8 descriptor⟩

theorem visibility_and_package_rules :
    includeWith (facts 0x0001 false false "x/C" "m" "()V") false = true ∧
    includeWith (facts 0x0004 false false "x/C" "m" "()V") false = true ∧
    includeWith (facts 0x0000 false false "x/C" "m" "()V") false = true ∧
    includeWith (facts 0x0002 false false "x/C" "m" "()V") false = false ∧
    includeWith (facts 0x0000 true false "x/C" "<init>" "()V") false = true := by decide +kernel

theorem synthetic_bridge_and_metadata_rules :
    includeWith (facts 0x1001 false false "x/C" "m" "()V") false = false ∧
    includeWith (facts 0x1001 true false "x/C" "m" "()V") false = true ∧
    includeWith (facts 0x1041 false false "x/C" "m" "()V") false = true ∧
    isKotlinMetadataSynthetic (facts 0x1001 true false "x/C" "m" "()V") = true ∧
    isKotlinMetadataSynthetic (facts 0x1041 true false "x/C" "m" "()V") = false := by decide +kernel

theorem default_constructor_and_value_adapter_exceptions :
    isDefaultArgumentMethod (facts 0x1009 true false "x/C" "m$default" "()V") = true ∧
    isSyntheticConstructor (facts 0x1001 true false "x/C" "<init>" "(Lkotlin/jvm/internal/DefaultConstructorMarker;)V") = true ∧
    isValueAdapter (facts 0x1009 true false "x/C" "box-impl" "()V") = true ∧
    isKotlinMetadataSynthetic (facts 0x1009 true false "x/C" "m$default" "()V") = false := by decide +kernel

theorem reified_helper_exceptions :
    isReifiedContextService (facts 0x1009 true false "androidx/core/content/ContextKt" "getSystemService" "(Landroid/content/Context;)Ljava/lang/Object;") = true ∧
    isReifiedActivityViewModel (facts 0x1009 true false "androidx/activity/ActivityViewModelLazyKt" "viewModels" "(Landroidx/activity/ComponentActivity;Lkotlin/jvm/functions/Function0;)Lkotlin/Lazy;") = true ∧
    isReifiedHiltViewModel (facts 0x1009 true false "androidx/hilt/navigation/compose/HiltViewModelKt" "hiltViewModel" "(Landroidx/lifecycle/ViewModelStoreOwner;Landroidx/compose/runtime/Composer;II)Landroidx/lifecycle/ViewModel;") = true := by decide +kernel

theorem metro_access_rules :
    isMetroAccessorWith (facts 0x1009 false true "x/C" "access$get" "()V") false = true ∧
    includeWith (facts 0x0002 false true "x/C" "<init>" "()V") true = true ∧
    includeWith (facts 0x0001 false false "x/C" "<clinit>" "()V") false = false := by decide +kernel

end ParserProofs.JVMClassfileAccess
end

section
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
end

section
namespace ParserProofs.JVMInterfaceDefaultForwarders

def mostSpecific (strictSubtypes : Array UInt64) (count : Nat) : Array UInt64 := Id.run do
  let mut selected := #[]
  let interfaces := List.range count
  for candidate in interfaces do
    let hasSubtype := interfaces.any fun other =>
      strictSubtypes[other * count + candidate]! != 0
    if !hasSubtype then
      selected := selected.push candidate.toUInt64
  return selected

structure Candidate where
  origin : UInt64
  declaration : UInt64
  source : Bool
  abstract : Bool
  shadowed : Bool
  hasLegacyDefault : Bool

inductive Dispatch where
  | source
  | foreignSpecial
  | foreignLegacy
  deriving DecidableEq

def dispatch (candidate : Candidate) : Dispatch :=
  if candidate.source then .source
  else if candidate.hasLegacyDefault then .foreignLegacy
  else .foreignSpecial

def eligible (candidate : Candidate) : Bool :=
  if candidate.source then !candidate.abstract else !candidate.shadowed

def replaces (strictDeclarationSubtype : UInt64 → UInt64 → Bool) (candidate prior : Candidate) : Bool :=
  if candidate.declaration != 0 && prior.declaration != 0 then
    strictDeclarationSubtype candidate.declaration prior.declaration
  else
    -- Distinct most-specific direct interfaces cannot be subtypes of each other.
    candidate.origin == prior.origin

def select (inheritedClassMethod : Bool) (existingPrivate : List Bool) (candidates : List Candidate)
    (strictDeclarationSubtype : UInt64 → UInt64 → Bool) : Option (Nat × Dispatch) :=
  if inheritedClassMethod || !existingPrivate.all id then none
  else
    let winner := candidates.zipIdx.foldl (fun prior (candidate, index) =>
      if !eligible candidate then prior
      else match prior with
        | none => some (candidate, index)
        | some (old, _) =>
          if replaces strictDeclarationSubtype candidate old then
            some (candidate, index)
          else prior) none
    winner.map fun (candidate, index) => (index, dispatch candidate)

theorem inheritedClassMethodBlocks (existing : List Bool) (candidates : List Candidate) (relation) :
    select true existing candidates relation = none := by simp [select]

theorem nonPrivateExistingBlocks (existing : List Bool) (candidates : List Candidate) (relation)
    (h : existing.all id = false) :
    select false existing candidates relation = none := by simp [select, h]

theorem abstractSourceCannotForward (candidate : Candidate)
    (source : candidate.source = true) (abstract : candidate.abstract = true) :
    eligible candidate = false := by simp [eligible, source, abstract]

theorem shadowedForeignCannotForward (candidate : Candidate)
    (source : candidate.source = false) (shadowed : candidate.shadowed = true) :
    eligible candidate = false := by simp [eligible, source, shadowed]

theorem knownDeclarationControlsReplacement (relation : UInt64 → UInt64 → Bool)
    (candidate prior : Candidate) (current : candidate.declaration ≠ 0) (previous : prior.declaration ≠ 0) :
    replaces relation candidate prior = relation candidate.declaration prior.declaration := by
  simp [replaces, current, previous]

end ParserProofs.JVMInterfaceDefaultForwarders
end

section
namespace ParserProofs.JVMMetadataFlags

namespace ClassfileAccess

def protectedMask : UInt16 := 0x0004
def finalMask : UInt16 := 0x0010
def abstractMask : UInt16 := 0x0400

end ClassfileAccess

def flag (enabled : Bool) (mask : UInt16) : UInt16 :=
  if enabled then mask else 0

def visibility (isPrivate isProtected isInternal : Bool) : UInt16 :=
  if isPrivate then 2 else if isProtected then 4 else if isInternal then 0 else 6

def methodVisibility (isPrivate isInternal : Bool) (access : UInt16) : UInt16 :=
  visibility isPrivate (!isInternal && access &&& ClassfileAccess.protectedMask != 0) isInternal

def modality (isAbstract isOpen : Bool) : UInt16 :=
  if isAbstract then 32 else flag isOpen 16

example (isProtected isInternal : Bool) : visibility true isProtected isInternal = 2 := rfl
example : visibility false true true = 4 := rfl
example : methodVisibility false true ClassfileAccess.protectedMask = 0 := rfl
example : methodVisibility false false ClassfileAccess.protectedMask = 4 := rfl
example : methodVisibility false false 0x0002 = 6 := rfl

end ParserProofs.JVMMetadataFlags
end

section
namespace ParserProofs.JVMMethodParameters

def allowedNameByte (byte : UInt8) : Bool :=
  byte != 46 && byte != 59 && byte != 91 && byte != 47

def checkNameByte (valid : Option Bool) (byte : UInt8) : Option Bool :=
  some (valid.getD true && allowedNameByte byte)

private theorem checkNameByte_foldl (bytes : List UInt8) (valid : Bool) :
    bytes.foldl checkNameByte (some valid) = some (valid && bytes.all allowedNameByte) := by
  induction bytes generalizing valid with
  | nil => simp
  | cons byte rest ih =>
    simp [checkNameByte, ih, Bool.and_assoc]

def validName (bytes : List UInt8) : Bool :=
  (bytes.foldl checkNameByte none).getD false

theorem validName_iff (bytes : List UInt8) :
    validName bytes = true ↔ bytes ≠ [] ∧
      ∀ byte ∈ bytes, byte ≠ 46 ∧ byte ≠ 59 ∧ byte ≠ 91 ∧ byte ≠ 47 := by
  have h : validName bytes = (!bytes.isEmpty && bytes.all allowedNameByte) := by
    cases bytes with
    | nil => rfl
    | cons byte rest => simp [validName, checkNameByte, checkNameByte_foldl]
  rw [h]
  simp [List.all_eq_true, allowedNameByte, and_assoc]

def countByte (count : Nat) : Option UInt8 :=
  if count < 256 then some (UInt8.ofNat count) else none

theorem countByte_exact (count : Nat) (byte : UInt8) :
    countByte count = some byte ↔ count < 256 ∧ byte.toNat = count := by
  unfold countByte
  split <;> rename_i h
  · simp [h, UInt8.toNat_ofNat', Nat.mod_eq_of_lt h, ← UInt8.toNat_inj, eq_comm]
  · simp [h]

structure Parameter where
  nameIndex : UInt16
  accessFlags : UInt16

def encodeU2 (value : UInt16) : List UInt8 :=
  [UInt8.ofNat (value.toNat / 256), UInt8.ofNat (value.toNat % 256)]

theorem encodeU2_bigEndian (value : UInt16) :
    ((encodeU2 value)[0]!).toNat * 256 + ((encodeU2 value)[1]!).toNat = value.toNat := by
  have h := value.toNat_lt
  simp [encodeU2, UInt8.toNat_ofNat']
  omega

def encodeParameter (parameter : Parameter) : List UInt8 :=
  encodeU2 parameter.nameIndex ++ encodeU2 parameter.accessFlags

def encode (parameters : List Parameter) : Option (List UInt8) :=
  (countByte parameters.length).map fun count => count :: parameters.flatMap encodeParameter

theorem entries_length (parameters : List Parameter) :
    (parameters.flatMap encodeParameter).length = 4 * parameters.length := by
  induction parameters with
  | nil => simp
  | cons parameter rest ih =>
    simp only [List.flatMap_cons, List.length_append, ih, encodeParameter, encodeU2,
      List.length_cons, List.length_nil]
    omega

theorem encode_count_and_length (parameters : List Parameter) (bytes : List UInt8)
    (h : encode parameters = some bytes) :
    ∃ count : UInt8, bytes.head? = some count ∧ count.toNat = parameters.length ∧
      bytes.length = 1 + 4 * parameters.length := by
  unfold encode at h
  cases hc : countByte parameters.length with
  | none => simp [hc] at h
  | some count =>
    simp [hc] at h
    subst bytes
    refine ⟨count, rfl, (countByte_exact _ _).mp hc |>.2, ?_⟩
    simp only [List.length_cons, entries_length]
    omega

private theorem entries_parameter_order (parameters : List Parameter) (i : Nat) (parameter : Parameter)
    (h : parameters[i]? = some parameter) :
    ((parameters.flatMap encodeParameter).drop (4 * i)).take 4 =
      encodeU2 parameter.nameIndex ++ encodeU2 parameter.accessFlags := by
  induction parameters generalizing i with
  | nil => simp at h
  | cons head tail ih =>
    cases i with
    | zero =>
      simp at h
      subst head
      simp [encodeParameter, encodeU2]
    | succ i =>
      have hIndex : 4 * (i + 1) = 4 + 4 * i := by omega
      simp only [List.getElem?_cons_succ] at h
      rw [List.flatMap_cons, hIndex, ← List.drop_drop]
      have front : (encodeParameter head ++ tail.flatMap encodeParameter).drop 4 =
          tail.flatMap encodeParameter := by
        simp [encodeParameter, encodeU2]
      rw [front]
      exact ih i h

theorem encode_parameter_order (parameters : List Parameter) (bytes : List UInt8) (i : Nat)
    (parameter : Parameter) (h : encode parameters = some bytes)
    (hParam : parameters[i]? = some parameter) :
    (bytes.drop (1 + 4 * i)).take 4 =
      encodeU2 parameter.nameIndex ++ encodeU2 parameter.accessFlags := by
  unfold encode at h
  cases hc : countByte parameters.length with
  | none => simp [hc] at h
  | some count =>
    simp [hc] at h
    subst bytes
    rw [Nat.add_comm, List.drop_succ_cons]
    exact entries_parameter_order parameters i parameter hParam

end ParserProofs.JVMMethodParameters
end

section
/-! Pure planning for JVM lowering of Kotlin Result companion calls. -/
namespace ParserProofs.JVMResultCompanionCall

inductive Lowering where
  | passThrough
  | successCarrier
  | successBoxed
  | failureCarrier
  | failureBoxed
  deriving DecidableEq, Repr

structure Input where
  ownerName : List UInt8
  calleeName : List UInt8
  isResolved : Bool
  isUserDeclaration : Bool
  argumentCount : Nat
  stdlibOnly : Bool

structure Decision where
  lowering : Lowering

def Decision.argumentEvaluationCount (decision : Decision) : UInt8 :=
  if decision.lowering == .passThrough then 0 else 1

private def passThrough : Decision := ⟨.passThrough⟩

/-- Selects the ABI path without evaluating any call arguments. -/
def decide (input : Input) : Decision :=
  if !input.isResolved || input.isUserDeclaration ||
      input.ownerName != "kotlin/Result$Companion".toUTF8.toList || input.argumentCount != 1 then
    passThrough
  else if input.calleeName == "success".toUTF8.toList then
    ⟨if input.stdlibOnly then .successBoxed else .successCarrier⟩
  else if input.calleeName == "failure".toUTF8.toList then
    ⟨if input.stdlibOnly then .failureBoxed else .failureCarrier⟩
  else
    passThrough

theorem passThrough_evaluates_no_arguments (input : Input)
    (selected : (decide input).lowering = .passThrough) :
    (decide input).argumentEvaluationCount = 0 := by
  simp [Decision.argumentEvaluationCount, selected]

theorem lowered_call_evaluates_one_argument (input : Input)
    (selected : (decide input).lowering ≠ .passThrough) :
    (decide input).argumentEvaluationCount = 1 := by
  simp [Decision.argumentEvaluationCount, selected]

end ParserProofs.JVMResultCompanionCall
end

section
namespace ParserProofs.JVMSequenceSuspension

structure Context where
  currentThis : Option UInt64 := none
  restricted : Option UInt64 := none
  deriving DecidableEq

structure Frame where
  receiver : Option UInt64
  receiverIsScope : Bool
  declaredSuspend : Bool
  suspendArgument : Bool
  inlineArgument : Bool

def functionContext (receiver : Option UInt64) (receiverIsScope isSuspend : Bool) : Context :=
  ⟨receiver, if receiverIsScope && isSuspend then receiver else none⟩

def enterLambda (context : Context) (frame : Frame) : Context :=
  let restricted :=
    if frame.declaredSuspend || frame.suspendArgument then
      if frame.receiverIsScope then frame.receiver else none
    else if frame.inlineArgument then context.restricted
    else none
  ⟨frame.receiver.or context.currentThis, restricted⟩

inductive Receiver where
  | implicit (extensionReceiver outer dispatch : Option UInt64) (memberExtension : Bool)
  | explicitThis (binding : Option UInt64)
  | other

def resolveReceiver (context : Context) : Receiver → Option UInt64
  | .implicit extensionReceiver outer dispatch memberExtension =>
    extensionReceiver.or ((if memberExtension then none else outer.or dispatch).or context.currentThis)
  | .explicitThis binding => binding.or context.currentThis
  | .other => none

structure Call where
  position : UInt64
  receiver : Receiver
  scopeMember : Bool := false
  scopeExtension : Bool := false
  scopeCallable : Bool := false
  hasReceiverArgument : Bool := false
  stdlibBuilder : Bool := false

def diagnosticPosition (context : Context) (call : Call) : Option UInt64 :=
  let scopeCall := call.scopeMember || call.scopeExtension || call.scopeCallable
  if call.stdlibBuilder || (call.scopeCallable && call.hasReceiverArgument) ||
      (!scopeCall && context.restricted.isNone) ||
      (scopeCall && context.restricted.isSome &&
        resolveReceiver context call.receiver == context.restricted) then none
  else some call.position

theorem inline_lambda_preserves_restriction
    (context : Context) (receiver : Option UInt64) (scope : Bool) :
    (enterLambda context ⟨receiver, scope, false, false, true⟩).restricted = context.restricted := rfl

theorem suspend_lambda_rebinds_restriction
    (context : Context) (receiver : Option UInt64) (inlineArgument : Bool) :
    (enterLambda context ⟨receiver, true, true, false, inlineArgument⟩).restricted = receiver := rfl

theorem ordinary_lambda_clears_restriction
    (context : Context) (receiver : Option UInt64) (scope : Bool) :
    (enterLambda context ⟨receiver, scope, false, false, false⟩).restricted = none := rfl

theorem diagnostic_refers_to_call (context : Context) (call : Call) (position : UInt64)
    (reported : diagnosticPosition context call = some position) : position = call.position := by
  simp only [diagnosticPosition] at reported
  split at reported
  · contradiction
  exact (Option.some.inj reported).symm

end ParserProofs.JVMSequenceSuspension
end

section
namespace ParserProofs.JvmStaticLowering

structure WrapperLayout where
  parameterOffset : UInt8
  returnsValue : Bool
  deriving DecidableEq

def wrapperLayout (parameterCount valueParameterCount : Nat) (returnsUnit : Bool) : WrapperLayout :=
  ⟨if parameterCount == valueParameterCount + 1 then 1 else 0, !returnsUnit⟩

structure CallMetadata where
  canThrow : Bool
  hasThrownResult : Bool
  isSuperCall : Bool
  hasQualifiedSuperType : Bool
  deriving DecidableEq

structure CallPlan where
  argumentOffset : UInt8
  metadata : CallMetadata
  deriving DecidableEq

def callPlan (isVirtual dropsReceiver hasArguments : Bool) (metadata : CallMetadata) : CallPlan :=
  ⟨if !isVirtual && dropsReceiver && hasArguments then 1 else 0,
   { metadata with
     isSuperCall := !isVirtual && metadata.isSuperCall
     hasQualifiedSuperType := !isVirtual && metadata.hasQualifiedSuperType }⟩

theorem wrapperLayout_explicitReceiver (valueParameterCount : Nat) (returnsUnit : Bool) :
    wrapperLayout (valueParameterCount + 1) valueParameterCount returnsUnit = ⟨1, !returnsUnit⟩ := by
  simp [wrapperLayout]

theorem callPlan_direct (dropsReceiver hasArguments : Bool) (metadata : CallMetadata) :
    callPlan false dropsReceiver hasArguments metadata =
      ⟨if dropsReceiver && hasArguments then 1 else 0, metadata⟩ := by
  cases metadata
  rfl

theorem callPlan_virtual (dropsReceiver hasArguments : Bool) (metadata : CallMetadata) :
    callPlan true dropsReceiver hasArguments metadata =
      ⟨0, { metadata with isSuperCall := false, hasQualifiedSuperType := false }⟩ := by
  rfl

theorem callPlan_empty (isVirtual dropsReceiver : Bool) (metadata : CallMetadata) :
    (callPlan isVirtual dropsReceiver false metadata).argumentOffset = 0 := by
  simp [callPlan]

end ParserProofs.JvmStaticLowering
end
