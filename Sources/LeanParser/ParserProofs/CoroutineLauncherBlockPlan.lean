import Init.Data.List.Find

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
