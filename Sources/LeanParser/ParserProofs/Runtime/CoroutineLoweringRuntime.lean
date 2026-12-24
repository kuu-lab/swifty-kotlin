import ParserProofs.CoroutineCallLoweringPlans

namespace ParserProofs.Runtime.CoroutineCapturePrefix

structure Input where
  words : Array UInt64
  nameByteCount : UInt64
  valueBase : UInt64
  captureBase : UInt64
  stride : UInt64

structure Result where
  count : UInt64

-- @describe word ParserProofs.Runtime.CoroutineCapturePrefix.run
def run (input : Input) : Result :=
  let nameLength := input.nameByteCount.toNat
  if nameLength > input.words.size then ⟨0⟩ else
  let name := (input.words.extract 0 nameLength).toList
  match ParserProofs.CoroutineCapturePrefix.lambdaExprID name with
  | none => ⟨0⟩
  | some id =>
    let midpoint := (input.valueBase.toInt64.toInt + input.captureBase.toInt64.toInt) / 2
    let boundary := midpoint - id * Int.ofNat input.stride.toNat
    let symbols := (input.words.extract nameLength input.words.size).toList
    ⟨UInt64.ofNat (ParserProofs.CoroutineCapturePrefix.leadingCount boundary symbols)⟩

end ParserProofs.Runtime.CoroutineCapturePrefix

namespace ParserProofs.Runtime.CoroutineLauncherBlockPlan

structure Input where
  words : Array UInt64
  qualifiedNameByteCount : UInt64
  functionNameByteCount : UInt64
  externalLinkByteCount : UInt64
  candidateCount : UInt64
  isSyntheticStub : Bool
  hasBoundScope : Bool
  receiverFirstMarker : Bool
  externalLinkLookupComplete : Bool

structure Result where
  shouldAdapt : Bool
  blockIndex : UInt64
  scopeFirst : Bool
  needsExternalLinkLookup : Bool

-- @describe word ParserProofs.Runtime.CoroutineLauncherBlockPlan.run
def run (input : Input) : Result :=
  let qualifiedNameByteCount := input.qualifiedNameByteCount.toNat
  let functionNameByteCount := input.functionNameByteCount.toNat
  let externalLinkByteCount := input.externalLinkByteCount.toNat
  let candidateCount := input.candidateCount.toNat
  let functionNameStart := qualifiedNameByteCount
  let externalLinkStart := functionNameStart + functionNameByteCount
  let candidatesStart := externalLinkStart + externalLinkByteCount
  let requiredWordCount := candidatesStart + candidateCount * 4
  if requiredWordCount > input.words.size then
    { shouldAdapt := false, blockIndex := 0, scopeFirst := false, needsExternalLinkLookup := false }
  else
    let qualifiedName := (input.words.extract 0 qualifiedNameByteCount).toList
    let functionName := (input.words.extract functionNameStart externalLinkStart).toList
    let externalLinkName := (input.words.extract externalLinkStart candidatesStart).toList
    let candidates := (List.range candidateCount).map fun index =>
      let offset := candidatesStart + index * 4
      {
        isSuspend := input.words.getD (offset + 0) 0 == 1
        hasReceiver := input.words.getD (offset + 1) 0 == 1
        parameterCount := input.words.getD (offset + 2) 0
        hasCallableValue := input.words.getD (offset + 3) 0 == 1
      }
    let plan := ParserProofs.CoroutineLauncherBlockPlan.run {
      qualifiedName
      functionName
      externalLinkName
      candidates := candidates.toArray
      isSyntheticStub := input.isSyntheticStub
      hasBoundScope := input.hasBoundScope
      receiverFirstMarker := input.receiverFirstMarker
      externalLinkLookupComplete := input.externalLinkLookupComplete
    }
    {
      shouldAdapt := plan.shouldAdapt
      blockIndex := plan.blockIndex
      scopeFirst := plan.scopeFirst
      needsExternalLinkLookup := plan.needsExternalLinkLookup
    }

end ParserProofs.Runtime.CoroutineLauncherBlockPlan
