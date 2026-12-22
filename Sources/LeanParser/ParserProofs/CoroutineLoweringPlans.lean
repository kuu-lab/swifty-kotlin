import Init.Data.List.Find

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
