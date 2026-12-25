import Init.Data.List.Find
import Std.Data.HashMap
import Std.Data.HashSet

section

/- Original module: CoroutineLoweringPlans. -/

namespace ParserProofs.CoroutineCapturePrefix

private def lambdaNamePrefix : List UInt64 :=
  "kk_lambda_".toUTF8.data.toList.map UInt8.toUInt64

private def decimalMagnitude (digits : List UInt64) (limit : Nat) : Option Nat :=
  if digits.isEmpty then none else
    digits.foldlM (init := 0) fun value byte =>
      if byte < 48 || byte > 57 then none else
        let next := value * 10 + (byte.toNat - 48)
        if next ≤ limit then some next else none

def lambdaExprID (name : List UInt64) : Option Int := do
  if !lambdaNamePrefix.isPrefixOf name then return ← none
  let suffix := name.drop lambdaNamePrefix.length
  match suffix with
  | 45 :: digits => return -(Int.ofNat (← decimalMagnitude digits 2147483648))
  | 43 :: digits => return Int.ofNat (← decimalMagnitude digits 2147483647)
  | digits => return Int.ofNat (← decimalMagnitude digits 2147483647)

def leadingCount (boundary : Int) (symbols : List UInt64) : Nat :=
  symbols.findIdx fun symbol => boundary ≤ symbol.toInt64.toInt

theorem leadingCount_le_length (boundary : Int) (symbols : List UInt64) :
    leadingCount boundary symbols ≤ symbols.length :=
  List.findIdx_le_length

theorem preceding_symbol_is_capture {boundary : Int} {symbols : List UInt64}
    {index : Nat} (earlier : index < leadingCount boundary symbols)
    (inBounds : index < symbols.length) :
    symbols[index].toInt64.toInt < boundary := by
  have h := List.not_of_lt_findIdx earlier
  simpa using h

theorem first_non_capture_at_boundary {boundary : Int} {symbols : List UInt64}
    (inBounds : leadingCount boundary symbols < symbols.length) :
    boundary ≤ symbols[leadingCount boundary symbols].toInt64.toInt := by
  exact of_decide_eq_true (List.findIdx_getElem (w := inBounds))

end ParserProofs.CoroutineCapturePrefix

namespace ParserProofs.CoroutineLauncherBlockPlan

structure Candidate where
  isSuspend : Bool
  hasReceiver : Bool
  parameterCount : UInt64
  hasCallableValue : Bool
  deriving Repr, DecidableEq

structure Input where
  qualifiedName : List UInt64
  functionName : List UInt64
  externalLinkName : List UInt64
  candidates : Array Candidate
  isSyntheticStub : Bool
  hasBoundScope : Bool
  receiverFirstMarker : Bool
  externalLinkLookupComplete : Bool
  deriving Repr, DecidableEq

structure Result where
  shouldAdapt : Bool
  blockIndex : UInt64
  scopeFirst : Bool
  needsExternalLinkLookup : Bool
  deriving Repr, DecidableEq

private def ascii (value : String) : List UInt64 :=
  value.toUTF8.data.toList.map UInt8.toUInt64

def hasCoroutinePackage (name : List UInt64) : Bool :=
  let packagePrefix := ascii "kotlinx.coroutines"
  packagePrefix.isPrefixOf name &&
    (name.length == packagePrefix.length || name[packagePrefix.length]? == some 46)

def hasSupportedFunctionName (name : List UInt64) : Bool :=
  name == ascii "runBlocking" || name == ascii "launch" || name == ascii "async" ||
    name == ascii "withContext" || name == ascii "withTimeout" || name == ascii "withTimeoutOrNull"

def hasSupportedTimeoutLink (name : List UInt64) : Bool :=
  name == ascii "kk_with_timeout" || name == ascii "kk_with_timeout_or_null_throwing"

def isSuspendReceiverWithoutParameters (candidate : Candidate) : Bool :=
  candidate.isSuspend && candidate.hasReceiver && candidate.parameterCount == 0

def scopeFirst (hasCallableValue receiverFirstMarker : Bool) : Bool :=
  hasCallableValue && receiverFirstMarker

def run (input : Input) : Result :=
  let selectedIndex := input.candidates.toList.findIdx? isSuspendReceiverWithoutParameters
  let isTargetName := hasCoroutinePackage input.qualifiedName &&
    hasSupportedFunctionName input.functionName
  let hasSupportedLink := hasSupportedTimeoutLink input.externalLinkName
  let hasCandidate := selectedIndex.isSome
  let needsExternalLinkLookup := isTargetName && hasCandidate && !input.hasBoundScope &&
    !input.isSyntheticStub && !hasSupportedLink && !input.externalLinkLookupComplete
  let shouldAdapt := isTargetName && hasCandidate && !input.hasBoundScope &&
    (input.isSyntheticStub || hasSupportedLink)
  let index := selectedIndex.getD 0
  let candidate := input.candidates.getD index (Candidate.mk false false 0 false)
  {
    shouldAdapt := shouldAdapt
    blockIndex := if shouldAdapt then UInt64.ofNat index else 0
    scopeFirst := shouldAdapt && scopeFirst candidate.hasCallableValue input.receiverFirstMarker
    needsExternalLinkLookup := needsExternalLinkLookup
  }

theorem scope_first_requires_callable (hasCallableValue receiverFirstMarker : Bool)
    (selected : scopeFirst hasCallableValue receiverFirstMarker = true) :
    hasCallableValue = true := by
  cases hasCallableValue <;> simp [scopeFirst] at selected ⊢

theorem scope_first_requires_receiver_marker (hasCallableValue receiverFirstMarker : Bool)
    (selected : scopeFirst hasCallableValue receiverFirstMarker = true) :
    receiverFirstMarker = true := by
  cases receiverFirstMarker <;> simp [scopeFirst] at selected ⊢

theorem candidate_requires_suspend_receiver_and_no_value_parameters
    (candidate : Candidate)
    (selected : isSuspendReceiverWithoutParameters candidate = true) :
    candidate.isSuspend = true ∧ candidate.hasReceiver = true ∧ candidate.parameterCount = 0 := by
  simp [isSuspendReceiverWithoutParameters] at selected
  exact ⟨selected.1.1, ⟨selected.1.2, selected.2⟩⟩

end ParserProofs.CoroutineLauncherBlockPlan

section

namespace ParserProofs.CoroutineBuilderReturnPlan

inductive BodySource where
  | missing
  | lambdaBody
  | functionValue
  deriving DecidableEq

def selectBody (isLambdaLiteral hasLambdaBodyType hasFunctionValueReturnType : Bool) : BodySource :=
  if isLambdaLiteral then
    if hasLambdaBodyType then .lambdaBody else .missing
  else if hasFunctionValueReturnType then .functionValue
  else .missing

inductive ReturnAction where
  | fallback
  | body
  | nullableBody
  | deferred
  deriving DecidableEq

def returnAction (isAsync isNullableTimeout : Bool) (body : BodySource) : ReturnAction :=
  if isAsync then .deferred
  else if body = .missing then .fallback
  else if isNullableTimeout then .nullableBody
  else .body

inductive DeferredAction where
  | fallback
  | projectElement
  | projectNullableAny
  deriving DecidableEq

def deferredAction (parameterCount argumentCount : Nat) (hasElement : Bool) : DeferredAction :=
  if parameterCount = 0 then .fallback
  else if hasElement then .projectElement
  else if argumentCount = parameterCount then .fallback
  else .projectNullableAny

theorem lambda_without_a_body_type_does_not_read_function_value (hasFunctionType : Bool) :
    selectBody true false hasFunctionType = .missing := rfl

theorem every_async_call_uses_deferred (isNullableTimeout : Bool) (body : BodySource) :
    returnAction true isNullableTimeout body = .deferred := rfl

theorem missing_non_async_body_keeps_fallback (isNullableTimeout : Bool) :
    returnAction false isNullableTimeout .missing = .fallback := rfl

theorem deferred_without_a_type_parameter_keeps_fallback (args : Nat) (hasElement : Bool) :
    deferredAction 0 args hasElement = .fallback := rfl

theorem deferred_uses_known_element (parameters args : Nat) :
    deferredAction (parameters + 1) args true = .projectElement := by
  simp [deferredAction]

theorem deferred_without_an_element_only_repairs_wrong_arity (parameters args : Nat) :
    deferredAction (parameters + 1) args false =
      if args = parameters + 1 then .fallback else .projectNullableAny := by
  simp [deferredAction]

end ParserProofs.CoroutineBuilderReturnPlan

end


section

/-
Core decision table for recognizing source-backed producer flow builder calls
whose lambda arguments are coroutine launcher lambdas. Mirrors the combination
checked by the compiler front end: symbol kind, source-backed provenance,
file origin / imported-stdlib provenance, simple name, fully qualified name,
external link name, and the lambda shape of the call argument.

Interned strings cross the bridge as opaque UInt64 identifiers (the runtime
interner id plus one, so zero is reserved for missing components). The fixed
vocabulary ids are inputs rather than constants because interning is a runtime
operation; the decision table itself lives here.
-/
set_option warningAsError true

namespace ParserProofs.CoroutineLauncherLambda

inductive LauncherCallee where
  | other
  | channelFlow
  | callbackFlow
  | produce
  | actor
  | runTest
  deriving DecidableEq, Repr

inductive LauncherLink where
  | none
  | channelFlowCreate
  | callbackFlowCreate
  | testRunBlocking
  | other
  deriving DecidableEq, Repr

structure LauncherNameIds where
  kotlinX : UInt64
  coroutines : UInt64
  flowPackage : UInt64
  channelsPackage : UInt64
  testPackage : UInt64
  channelFlow : UInt64
  callbackFlow : UInt64
  produce : UInt64
  actor : UInt64
  runTest : UInt64
  deriving DecidableEq, Repr

structure BuilderFacts where
  symbolName : UInt64
  kindIsFunction : Bool
  sourceBacked : Bool
  hasFile : Bool
  fileBundledStdlib : Bool
  importedStdlib : Bool
  link : LauncherLink
  fqLength : UInt64
  fq0 : UInt64
  fq1 : UInt64
  fq2 : UInt64
  fq3 : UInt64
  deriving DecidableEq, Repr

def classifyCallee (ids : LauncherNameIds) (symbolName : UInt64) : LauncherCallee :=
  if symbolName == ids.channelFlow then .channelFlow
  else if symbolName == ids.callbackFlow then .callbackFlow
  else if symbolName == ids.produce then .produce
  else if symbolName == ids.actor then .actor
  else if symbolName == ids.runTest then .runTest
  else .other

/-- Provenance gate: a symbol with a source file must originate in the bundled
stdlib, and a symbol without one must be an imported stdlib record. This is
what keeps a same-named user function (even one declared inside a
`kotlinx.coroutines.*` package) from being treated as a launcher builder. -/
def originOk (facts : BuilderFacts) : Bool :=
  if facts.hasFile then facts.fileBundledStdlib else facts.importedStdlib

def fqMatches (ids : LauncherNameIds) (facts : BuilderFacts)
    (package name : UInt64) : Bool :=
  facts.fqLength == 4 &&
    facts.fq0 == ids.kotlinX &&
    facts.fq1 == ids.coroutines &&
    facts.fq2 == package &&
    facts.fq3 == name

def builderMatch (ids : LauncherNameIds) (facts : BuilderFacts) : Bool :=
  match classifyCallee ids facts.symbolName with
  | .channelFlow =>
      fqMatches ids facts ids.flowPackage ids.channelFlow && facts.link == .channelFlowCreate
  | .callbackFlow =>
      fqMatches ids facts ids.flowPackage ids.callbackFlow && facts.link == .callbackFlowCreate
  | .produce =>
      fqMatches ids facts ids.channelsPackage ids.produce
  | .actor =>
      fqMatches ids facts ids.channelsPackage ids.actor
  | .runTest =>
      fqMatches ids facts ids.testPackage ids.runTest && facts.link == .testRunBlocking
  | .other => false

def builderEligible (ids : LauncherNameIds) (facts : BuilderFacts) : Bool :=
  facts.kindIsFunction && facts.sourceBacked && originOk facts && builderMatch ids facts

def marksLauncherLambda (ids : LauncherNameIds) (facts : BuilderFacts)
    (argIsLambdaLiteral : Bool) : Bool :=
  builderEligible ids facts && argIsLambdaLiteral

theorem mark_iff_eligible_and_lambda (ids : LauncherNameIds) (facts : BuilderFacts)
    (argIsLambdaLiteral : Bool) :
    marksLauncherLambda ids facts argIsLambdaLiteral =
      (builderEligible ids facts && argIsLambdaLiteral) := rfl

theorem non_lambda_argument_never_marked (ids : LauncherNameIds) (facts : BuilderFacts) :
    marksLauncherLambda ids facts false = false := by
  simp [marksLauncherLambda]

theorem marked_argument_is_lambda (ids : LauncherNameIds) (facts : BuilderFacts)
    (argIsLambdaLiteral : Bool) (marked : marksLauncherLambda ids facts argIsLambdaLiteral = true) :
    argIsLambdaLiteral = true := by
  simp [marksLauncherLambda] at marked
  exact marked.2

theorem non_function_never_eligible (ids : LauncherNameIds) (facts : BuilderFacts)
    (notFunction : facts.kindIsFunction = false) :
    builderEligible ids facts = false := by
  simp [builderEligible, notFunction]

theorem non_source_backed_never_eligible (ids : LauncherNameIds) (facts : BuilderFacts)
    (notSourceBacked : facts.sourceBacked = false) :
    builderEligible ids facts = false := by
  simp [builderEligible, notSourceBacked]

/-- A same-named user function is never eligible: when the file origin is not
the bundled stdlib the provenance gate fails, no matter how well the name,
fully qualified name, and external link match. -/
theorem user_file_origin_never_eligible (ids : LauncherNameIds) (facts : BuilderFacts)
    (hasFile : facts.hasFile = true) (userOrigin : facts.fileBundledStdlib = false) :
    builderEligible ids facts = false := by
  simp [builderEligible, originOk, hasFile, userOrigin]

/-- A symbol without a source file is eligible only through the imported
stdlib record path. -/
theorem non_imported_fileless_never_eligible (ids : LauncherNameIds) (facts : BuilderFacts)
    (noFile : facts.hasFile = false) (notImported : facts.importedStdlib = false) :
    builderEligible ids facts = false := by
  simp [builderEligible, originOk, noFile, notImported]

theorem imported_stdlib_provenance_passes_gate (facts : BuilderFacts)
    (noFile : facts.hasFile = false) (imported : facts.importedStdlib = true) :
    originOk facts = true := by
  simp [originOk, noFile, imported]

theorem unknown_callee_never_matches (ids : LauncherNameIds) (facts : BuilderFacts)
    (other : classifyCallee ids facts.symbolName = .other) :
    builderMatch ids facts = false := by
  simp [builderMatch, other]

theorem wrong_fq_length_never_matches (ids : LauncherNameIds) (facts : BuilderFacts)
    (length : facts.fqLength ≠ 4) :
    builderMatch ids facts = false := by
  have hfq : ∀ package name, fqMatches ids facts package name = false := by
    intro package name
    simp [fqMatches]
    intro hlength
    exact absurd hlength length
  simp [builderMatch, hfq]
  cases classifyCallee ids facts.symbolName <;> simp

/-- `produce` carries no external link requirement in the decision table: its
match is exactly the fully qualified name check, so the link fact cannot
influence the outcome. -/
theorem produce_match_is_fq_match_only (ids : LauncherNameIds) (facts : BuilderFacts)
    (isProduce : classifyCallee ids facts.symbolName = .produce) :
    builderMatch ids facts = fqMatches ids facts ids.channelsPackage ids.produce := by
  simp [builderMatch, isProduce]

theorem actor_match_is_fq_match_only (ids : LauncherNameIds) (facts : BuilderFacts)
    (isActor : classifyCallee ids facts.symbolName = .actor) :
    builderMatch ids facts = fqMatches ids facts ids.channelsPackage ids.actor := by
  simp [builderMatch, isActor]

/-- `channelFlow` without the `kk_channel_flow_create` link is not a producer
flow builder, even when the fully qualified name matches: a source shadow in
user code keeps the original call. -/
theorem channel_flow_requires_exact_link (ids : LauncherNameIds) (facts : BuilderFacts)
    (isChannelFlow : classifyCallee ids facts.symbolName = .channelFlow)
    (wrongLink : facts.link ≠ .channelFlowCreate) :
    builderMatch ids facts = false := by
  simp only [builderMatch, isChannelFlow]
  revert wrongLink
  cases facts.link <;> simp

theorem callback_flow_requires_exact_link (ids : LauncherNameIds) (facts : BuilderFacts)
    (isCallbackFlow : classifyCallee ids facts.symbolName = .callbackFlow)
    (wrongLink : facts.link ≠ .callbackFlowCreate) :
    builderMatch ids facts = false := by
  simp only [builderMatch, isCallbackFlow]
  revert wrongLink
  cases facts.link <;> simp

theorem run_test_requires_exact_link (ids : LauncherNameIds) (facts : BuilderFacts)
    (isRunTest : classifyCallee ids facts.symbolName = .runTest)
    (wrongLink : facts.link ≠ .testRunBlocking) :
    builderMatch ids facts = false := by
  simp only [builderMatch, isRunTest]
  revert wrongLink
  cases facts.link <;> simp

end ParserProofs.CoroutineLauncherLambda

end

section

-- KUU-4855: coroutine spill slot layout. Each spilled expression is assigned
-- the slot equal to its position in the ordered spill list, so every target
-- is covered and slots are position-injective — distinct positions never
-- share a slot, which is what keeps spill and restore consistent for
-- different expressions across type shapes. Because a single map drives both
-- emission sites in the product code, spill and restore use the same slot
-- for a given expression by construction.

namespace ParserProofs

/-- Assign sequential slots starting at `start`. -/
def assignSlotsFrom {α : Type} : List α → Nat → List (α × Nat)
  | [], _ => []
  | x :: rest, start => (x, start) :: assignSlotsFrom rest (start + 1)

/-- The product layout: slots start at zero. -/
def assignSlots {α : Type} (xs : List α) : List (α × Nat) :=
  assignSlotsFrom xs 0

/-- Lookup the slot assigned to a target. -/
def lookupSpillSlot {α : Type} [BEq α] (target : α) : List (α × Nat) → Option Nat
  | [] => none
  | (x, slot) :: rest => if x == target then some slot else lookupSpillSlot target rest

/-- The slots are exactly `start, start + 1, …` in order — the specification
    of the layout. -/
theorem assignSlotsFrom_slots {α : Type} (xs : List α) (start : Nat) :
    (assignSlotsFrom xs start).map Prod.snd = List.range' start xs.length := by
  induction xs generalizing start with
  | nil => simp [assignSlotsFrom]
  | cons x rest ih =>
      simp only [assignSlotsFrom, List.map, List.length]
      have hrange : List.range' start (rest.length + 1)
          = start :: List.range' (start + 1) rest.length := rfl
      rw [hrange, ih (start + 1)]

/-- Elements of `range' s n` are at least `s`. -/
theorem mem_range'_ge (s n m : Nat) (h : m ∈ List.range' s n) : s ≤ m := by
  induction n generalizing s with
  | zero => cases h
  | succ k ih =>
      have h2 : m = s ∨ m ∈ List.range' (s + 1) k := List.mem_cons.mp h
      cases h2 with
      | inl heq => omega
      | inr hmem => have := ih (s + 1) hmem; omega

/-- Slots are pairwise distinct: no two positions share a slot, whatever the
    expressions are. -/
theorem slots_nodup {α : Type} (xs : List α) (start : Nat) :
    ((assignSlotsFrom xs start).map Prod.snd).Nodup := by
  rw [assignSlotsFrom_slots]
  have hnodup : ∀ s n, (List.range' s n).Nodup := by
    intro s n
    induction n generalizing s with
    | zero => simp [List.range']
    | succ k ih =>
        have hcons : List.range' s (k + 1) = s :: List.range' (s + 1) k := rfl
        rw [hcons, List.nodup_cons]
        exact ⟨fun hmem => by
          have := mem_range'_ge (s + 1) k s hmem
          omega, ih (s + 1)⟩
  exact hnodup start xs.length

/-- Coverage: every target in the input list is assigned a slot. -/
theorem all_targets_assigned {α : Type} [BEq α] [LawfulBEq α]
    (target : α) (xs : List α) (start : Nat) (h : target ∈ xs) :
    (lookupSpillSlot target (assignSlotsFrom xs start)).isSome := by
  induction xs generalizing start with
  | nil => cases h
  | cons x rest ih =>
      simp only [assignSlotsFrom, lookupSpillSlot]
      cases hbeq : (x == target) with
      | true => simp
      | false =>
          simp only [Bool.false_eq_true, ↓reduceIte]
          have h2 : target = x ∨ target ∈ rest := List.mem_cons.mp h
          cases h2 with
          | inl heq =>
              subst heq
              simp at hbeq
          | inr hmem =>
              exact ih (start + 1) hmem

/-- The head of the spill list gets exactly the starting slot. -/
theorem head_slot {α : Type} [BEq α] [LawfulBEq α]
    (x : α) (rest : List α) (start : Nat) :
    lookupSpillSlot x (assignSlotsFrom (x :: rest) start) = some start := by
  simp only [assignSlotsFrom, lookupSpillSlot]
  simp

/-- Every assigned slot is at least the starting index, so slot zero belongs
    to the first spilled expression and restores never read a negative slot. -/
theorem lookupSpillSlot_ge_start {α : Type} [BEq α]
    (target : α) (xs : List α) (start n : Nat)
    (h : lookupSpillSlot target (assignSlotsFrom xs start) = some n) :
    start ≤ n := by
  induction xs generalizing start with
  | nil => simp [assignSlotsFrom, lookupSpillSlot] at h
  | cons x rest ih =>
      simp only [assignSlotsFrom, lookupSpillSlot] at h
      split at h
      · injection h with hn; omega
      · have := ih (start + 1) h
        omega

end ParserProofs

end

end

section

/- Original module: SuspendFunctionPlans. -/

section

-- KUU-4906: suspend conversion source selection. Converting a value to a
-- suspend function type is possible only for a non-suspend function source;
-- already-suspend inputs and non-function sources are distinguished.

namespace ParserProofs

/-- The shape of the conversion source. -/
inductive ConversionSource where
  /-- source is a function type directly -/
  | functionType (isSuspend : Bool) (nonNull : Bool)
  /-- source is a class type with a direct non-suspend nominal function -/
  | classDirectFunction (nonNull : Bool)
  /-- source is a class type resolvable only through an inherited FunctionN interface -/
  | classInheritedOnly
  /-- source is a class type with no usable function interface -/
  | classNoFunction
  /-- source is neither a function type nor a class type -/
  | other

/-- The conversion decision. -/
inductive ConversionDecision where
  /-- conversion proceeds with the source's own function type -/
  | useDirect
  /-- conversion proceeds through the inherited non-suspend FunctionN interface -/
  | useInherited
  /-- no conversion is possible -/
  | reject

/-- The source-selection decision mirroring `suspendConversionSourceFunctionType`:
    conversion requires a suspend function target, a non-suspend non-null
    function source; class-typed sources prefer their direct function type and
    fall back to the inherited interface. -/
def conversionDecision (targetIsSuspendFunction : Bool) : ConversionSource → ConversionDecision
  | .functionType isSuspend nonNull =>
      if targetIsSuspendFunction && !isSuspend && nonNull then .useDirect else .reject
  | .classDirectFunction nonNull =>
      if targetIsSuspendFunction && nonNull then .useDirect else .reject
  | .classInheritedOnly =>
      if targetIsSuspendFunction then .useInherited else .reject
  | _ => .reject

/-- An already-suspend function source is never converted. -/
theorem suspend_source_rejected (targetIsSuspendFunction nonNull : Bool) :
    conversionDecision targetIsSuspendFunction (.functionType true nonNull) = .reject := by
  cases targetIsSuspendFunction <;> cases nonNull <;> rfl

/-- A non-function source is never converted. -/
theorem other_source_rejected (targetIsSuspendFunction : Bool) :
    conversionDecision targetIsSuspendFunction .other = .reject := rfl

/-- Without a suspend function target, nothing converts. -/
theorem no_suspend_target_rejected (source : ConversionSource) :
    conversionDecision false source = .reject := by
  cases source with
  | functionType isSuspend nonNull => cases isSuspend <;> cases nonNull <;> rfl
  | classDirectFunction nonNull => cases nonNull <;> rfl
  | classInheritedOnly => rfl
  | classNoFunction => rfl
  | other => rfl

/-- Successful conversion of a direct function type implies the source is
    non-suspend and non-null. -/
theorem direct_success_non_suspend (nonNull : Bool) :
    conversionDecision true (.functionType false nonNull) = .useDirect → nonNull = true := by
  cases nonNull <;> simp [conversionDecision]

end ParserProofs

end

section

namespace ParserProofs

def reshapeSuspendArgIndices (argCount masks : Nat) : List Nat :=
  let dropCount := if masks == 0 then 0 else masks + 1
  let keepCount := argCount - dropCount
  (List.range keepCount) ++ [argCount] ++ (List.range dropCount).map fun i => keepCount + i

theorem reshape_length (argCount masks : Nat) (h : masks = 0 ∨ masks + 1 ≤ argCount) :
    (reshapeSuspendArgIndices argCount masks).length = argCount + 1 := by
  unfold reshapeSuspendArgIndices
  simp only [List.length_append, List.length_range, List.length_map, List.length_cons, List.length_nil]
  split
  · omega
  · rename_i hn
    have hle : masks + 1 ≤ argCount := by
      cases h with
      | inl hz => simp [hz] at hn
      | inr hle => exact hle
    omega

theorem reshape_frame_present (argCount masks : Nat) :
    argCount ∈ reshapeSuspendArgIndices argCount masks := by
  unfold reshapeSuspendArgIndices
  simp [List.mem_append]

end ParserProofs

end

section

namespace ParserProofs.SuspendObjectEntries

inductive Event where
  | literal (expr value : UInt64)
  | copy (source target : UInt64)
  | interface (typeExpr slot : UInt64)
  | method (slot instruction : UInt64)

private inductive Fact where
  | unknown
  | literal (value : UInt64)
  | ambiguous
  deriving DecidableEq, Inhabited

private def Fact.join (left right : Fact) : Fact :=
  match left, right with
  | .unknown, fact | fact, .unknown => fact
  | .literal a, .literal b => if a = b then .literal a else .ambiguous
  | _, _ => .ambiguous

private def Fact.rank : Fact → Nat
  | .unknown => 0
  | .literal _ => 1
  | .ambiguous => 2

private theorem Fact.join_ambiguous (right : Fact) :
    Fact.join .ambiguous right = .ambiguous := by
  cases right <;> rfl

private theorem Fact.join_raises_rank (left right : Fact) (h : left.join right ≠ left) :
    left.rank < (left.join right).rank := by
  cases left <;> cases right <;> simp [Fact.join, Fact.rank] at h ⊢
  rename_i a b
  split <;> simp_all

private def collectFacts (events : Array Event) : Std.HashMap UInt64 Fact := Id.run do
  let mut facts : Std.HashMap UInt64 Fact := {}
  let mut successors : Std.HashMap UInt64 (List UInt64) := {}
  let mut pending : List UInt64 := []
  for event in events do
    match event with
    | .literal expr value =>
      let previous := facts.getD expr .unknown
      let next := previous.join (.literal value)
      if next ≠ previous then
        facts := facts.insert expr next
        pending := expr :: pending
    | .copy source target =>
      successors := successors.insert source (target :: successors.getD source [])
    | _ => pure ()
  repeat
    let expr :: rest := pending | break
    pending := rest
    let fact := facts.getD expr .unknown
    for target in successors.getD expr [] do
      let previous := facts.getD target .unknown
      let next := previous.join fact
      if next ≠ previous then
        facts := facts.insert target next
        pending := target :: pending
  return facts

def plan (suspendTypes : Std.HashSet UInt64) (events : Array Event) : Array UInt64 := Id.run do
  let facts := collectFacts events
  let mut suspendSlots : Std.HashSet UInt64 := {}
  let mut registrations := #[]
  for event in events do
    match event with
    | .interface typeExpr slot =>
      if let .literal value := facts.getD typeExpr .unknown then
        if suspendTypes.contains value then
          suspendSlots := suspendSlots.insert slot
    | .method slot instruction =>
      if suspendSlots.contains slot then
        registrations := registrations.push instruction
    | _ => pure ()
  return registrations

end ParserProofs.SuspendObjectEntries

end

end

/- Channel member and receive call lowering plans. -/

section

namespace ParserProofs.BroadcastChannelPropertyGetterDispatch

inductive OwnerKind where
  | other
  | interface
  deriving BEq, DecidableEq, Repr

inductive PropertyKind where
  | other
  | property
  deriving BEq, DecidableEq, Repr

inductive CalleeKind where
  | other
  | property
  | getterAccessor
  | setterAccessor
  deriving BEq, DecidableEq, Repr

structure Input where
  receiverSymbol : Option UInt64
  broadcastChannelSymbol : Option UInt64
  ownerKind : OwnerKind
  propertyKind : PropertyKind
  calleeKind : CalleeKind
  propertyRuntimeBridge : Bool
  accessorRuntimeBridge : Bool
  getterSlot : Option UInt64
  extensionGetterSymbol : Option UInt64
  syntheticGetterSymbol : UInt64
  interfaceTypeID : UInt64
  deriving Repr

structure Target where
  getterSymbol : UInt64
  interfaceTypeID : UInt64
  methodSlot : UInt64
  usesExtensionGetter : Bool
  deriving BEq, DecidableEq, Repr

def calleeCanReadProperty : CalleeKind → Bool
  | .property | .getterAccessor => true
  | .setterAccessor | .other => false

def plan (input : Input) : Option Target :=
  if input.receiverSymbol.isSome
      && input.receiverSymbol == input.broadcastChannelSymbol
      && input.ownerKind == .interface
      && input.propertyKind == .property
      && calleeCanReadProperty input.calleeKind
      && (input.propertyRuntimeBridge || input.accessorRuntimeBridge) then
    match input.getterSlot with
    | none => none
    | some methodSlot =>
      match input.extensionGetterSymbol with
      | some getterSymbol => some {
          getterSymbol
          interfaceTypeID := input.interfaceTypeID
          methodSlot
          usesExtensionGetter := true
        }
      | none => some {
          getterSymbol := input.syntheticGetterSymbol
          interfaceTypeID := input.interfaceTypeID
          methodSlot
          usesExtensionGetter := false
        }
  else
    none

end ParserProofs.BroadcastChannelPropertyGetterDispatch

end

section

namespace ParserProofs.ChannelReceiveCallPlan

structure Plan where
  appendContinuationPlaceholder : Bool
  appendOutValueSlot : Bool
  appendOutThrownArgument : Bool
  allocateOutThrownSlot : Bool
  deriving DecidableEq

def plan (argumentCount : Nat) (usesThrownChannel : Bool) : Plan :=
  { appendContinuationPlaceholder := argumentCount == 1
    appendOutValueSlot := true
    appendOutThrownArgument := true
    allocateOutThrownSlot := usesThrownChannel }

theorem continuation_placeholder_iff (argumentCount : Nat) (usesThrownChannel : Bool) :
    (plan argumentCount usesThrownChannel).appendContinuationPlaceholder = true ↔ argumentCount = 1 := by
  simp [plan]

theorem value_slot_argument_always_appended (argumentCount : Nat) (usesThrownChannel : Bool) :
    (plan argumentCount usesThrownChannel).appendOutValueSlot = true := by
  simp [plan]

theorem thrown_argument_always_appended (argumentCount : Nat) (usesThrownChannel : Bool) :
    (plan argumentCount usesThrownChannel).appendOutThrownArgument = true := by
  simp [plan]

theorem thrown_slot_iff (argumentCount : Nat) (usesThrownChannel : Bool) :
    (plan argumentCount usesThrownChannel).allocateOutThrownSlot = usesThrownChannel := by
  simp [plan]

end ParserProofs.ChannelReceiveCallPlan

end
