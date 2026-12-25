import ParserProofs.CoroutineCallLoweringPlans

section


namespace ParserProofs.Runtime.CoroutineBuilderReturnPlan

open ParserProofs.CoroutineBuilderReturnPlan

structure Input where
  isAsync : Bool
  isNullableTimeout : Bool
  isLambdaLiteral : Bool
  hasLambdaBodyType : Bool
  hasFunctionValueReturnType : Bool

structure Result where
  bodySource : BodySource
  returnAction : ReturnAction

-- @describe scalar ParserProofs.Runtime.CoroutineBuilderReturnPlan.run
def run (input : Input) : Result :=
  let body := selectBody input.isLambdaLiteral input.hasLambdaBodyType
    input.hasFunctionValueReturnType
  ⟨body, returnAction input.isAsync input.isNullableTimeout body⟩

end ParserProofs.Runtime.CoroutineBuilderReturnPlan

end

section

/-
Record-shaped coroutine launcher lambda verdict for the generated word
binding. One row per call argument: the builder facts are repeated per row and
the per-argument lambda shape decides whether that argument is marked.
-/

namespace ParserProofs.Runtime.CoroutineLauncherLambda

open ParserProofs.CoroutineLauncherLambda

structure LauncherInput where
  symbolName : UInt64
  kindIsFunction : Bool
  sourceBacked : Bool
  hasFile : Bool
  fileBundledStdlib : Bool
  importedStdlib : Bool
  externalLink : LauncherLink
  fqLength : UInt64
  fq0 : UInt64
  fq1 : UInt64
  fq2 : UInt64
  fq3 : UInt64
  kotlinX : UInt64
  coroutines : UInt64
  flowPackage : UInt64
  channelsPackage : UInt64
  testPackage : UInt64
  channelFlowName : UInt64
  callbackFlowName : UInt64
  produceName : UInt64
  actorName : UInt64
  runTestName : UInt64
  argIsLambdaLiteral : Bool

structure LauncherResult where
  builderEligible : Bool
  mark : Bool

-- @describe word ParserProofs.Runtime.CoroutineLauncherLambda.run
def run (input : LauncherInput) : LauncherResult :=
  let ids : LauncherNameIds := {
    kotlinX := input.kotlinX
    coroutines := input.coroutines
    flowPackage := input.flowPackage
    channelsPackage := input.channelsPackage
    testPackage := input.testPackage
    channelFlow := input.channelFlowName
    callbackFlow := input.callbackFlowName
    produce := input.produceName
    actor := input.actorName
    runTest := input.runTestName
  }
  let facts : BuilderFacts := {
    symbolName := input.symbolName
    kindIsFunction := input.kindIsFunction
    sourceBacked := input.sourceBacked
    hasFile := input.hasFile
    fileBundledStdlib := input.fileBundledStdlib
    importedStdlib := input.importedStdlib
    link := input.externalLink
    fqLength := input.fqLength
    fq0 := input.fq0
    fq1 := input.fq1
    fq2 := input.fq2
    fq3 := input.fq3
  }
  ⟨builderEligible ids facts, marksLauncherLambda ids facts input.argIsLambdaLiteral⟩

end ParserProofs.Runtime.CoroutineLauncherLambda

end

section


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

end

section


namespace ParserProofs.Runtime.DeferredReturnPlan

open ParserProofs.CoroutineBuilderReturnPlan

structure Input where
  parameterCount : UInt64
  argumentCount : UInt64
  hasElement : Bool

structure Result where
  action : DeferredAction

-- @describe scalar ParserProofs.Runtime.DeferredReturnPlan.run
def run (input : Input) : Result :=
  ⟨deferredAction input.parameterCount.toNat input.argumentCount.toNat input.hasElement⟩

end ParserProofs.Runtime.DeferredReturnPlan

end

section

/-
Record-shaped spill slot layout for the generated word binding.
Input: count, then per-expression opaque id. Output: valid flag, then one slot
index per expression in input order.
-/

namespace ParserProofs.Runtime.SpillSlotLayout

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  valid : UInt8
  slots : Array UInt64

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

-- @describe word ParserProofs.Runtime.SpillSlotLayout.run
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let count := (wordAt words 0).toNat
  let valid := words.size == 1 + count
  let exprs := (List.range count).map fun index => wordAt words (1 + index)
  let slots := assignSlots exprs
  ⟨if valid then 1 else 0, slots.map (fun pair => pair.2.toUInt64) |>.toArray⟩

end ParserProofs.Runtime.SpillSlotLayout

end

section

/-
Record-shaped suspend argument reshape scan for the generated word binding.
-/

namespace ParserProofs.Runtime.SuspendArgumentReshape

structure Input where
  argCount : UInt64
  masks : UInt64

structure Result where
  indices : Array UInt64

-- @describe word ParserProofs.Runtime.SuspendArgumentReshape.run
def run (input : Input) : Result :=
  ⟨((ParserProofs.reshapeSuspendArgIndices input.argCount.toNat input.masks.toNat).map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.SuspendArgumentReshape

end

section


namespace ParserProofs.Runtime.SuspendConversion

structure ConversionScalarInput where
  targetIsSuspendFunction : Bool
  kind : UInt8
  isSuspend : Bool
  nonNull : Bool

structure ConversionScalarResult where
  decision : ParserProofs.ConversionDecision

private def decodeSource (kind : UInt8) (isSuspend nonNull : Bool) : ParserProofs.ConversionSource :=
  match kind.toNat with
  | 0 => .functionType isSuspend nonNull
  | 1 => .classDirectFunction nonNull
  | 2 => .classInheritedOnly
  | 3 => .classNoFunction
  | _ => .other

-- @describe scalar ParserProofs.Runtime.SuspendConversion.run
def run (input : ConversionScalarInput) : ConversionScalarResult :=
  ⟨ParserProofs.conversionDecision
    input.targetIsSuspendFunction (decodeSource input.kind input.isSuspend input.nonNull)⟩

end ParserProofs.Runtime.SuspendConversion

end

section


namespace ParserProofs.Runtime.SuspendObjectEntryScan

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt8
  registrations : Array UInt64

/- The type count and type IDs are followed by three-word events:
   (0, expression, literal bits), (1, source, target),
   (2, type expression, slot expression), (3, slot expression, KIR index). -/
private def decode (words : Array UInt64) : Option (Std.HashSet UInt64 × Array SuspendObjectEntries.Event) := do
  let typeCount := (← words[0]?).toNat
  if typeCount >= words.size then failure else
  let start := typeCount + 1
  let eventWords := words.size - start
  if eventWords % 3 != 0 then failure else
  let mut types : Std.HashSet UInt64 := {}
  for i in [1:start] do
    types := types.insert (← words[i]?)
  let mut events := Array.mkEmpty (eventWords / 3)
  for i in [0:eventWords / 3] do
    let offset := start + 3 * i
    let tag ← words[offset]?
    let first ← words[offset + 1]?
    let second ← words[offset + 2]?
    let event ← match tag with
      | 0 => some (.literal first second)
      | 1 => some (.copy first second)
      | 2 => some (.interface first second)
      | 3 => some (.method first second)
      | _ => none
    events := events.push event
  return (types, events)

-- @describe word ParserProofs.Runtime.SuspendObjectEntryScan.run
def run (input : Input) : Result :=
  match decode input.words with
  | none => ⟨0, #[]⟩
  | some (types, events) => ⟨1, SuspendObjectEntries.plan types events⟩

end ParserProofs.Runtime.SuspendObjectEntryScan

end
