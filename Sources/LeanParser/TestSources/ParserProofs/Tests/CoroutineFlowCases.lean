import ParserProofs.CoroutineCallLoweringPlans
import ParserProofs.CoroutineGC
import ParserProofs.Flow
import ParserProofs.ChannelCallPlans

section

/- Original module: CoroutineLauncherLambda. -/

set_option warningAsError true

namespace ParserProofs.Tests.CoroutineLauncherLambda

open ParserProofs.CoroutineLauncherLambda

-- Concrete interned-id vocabulary for the examples: interning is a runtime
-- operation, so any distinct values exercise the same decision table.
private def ids : LauncherNameIds := {
  kotlinX := 1
  coroutines := 2
  flowPackage := 3
  channelsPackage := 4
  testPackage := 5
  channelFlow := 6
  callbackFlow := 7
  produce := 8
  actor := 9
  runTest := 10
}

private def facts (symbolName : UInt64) (link : LauncherLink) (fq : UInt64 × UInt64 × UInt64 × UInt64) : BuilderFacts := {
  symbolName := symbolName
  kindIsFunction := true
  sourceBacked := true
  hasFile := true
  fileBundledStdlib := true
  importedStdlib := false
  link := link
  fqLength := 4
  fq0 := fq.1
  fq1 := fq.2.1
  fq2 := fq.2.2.1
  fq3 := fq.2.2.2
}

private def flowFq (name : UInt64) : UInt64 × UInt64 × UInt64 × UInt64 := (1, 2, 3, name)
private def channelsFq (name : UInt64) : UInt64 × UInt64 × UInt64 × UInt64 := (1, 2, 4, name)
private def testFq (name : UInt64) : UInt64 × UInt64 × UInt64 × UInt64 := (1, 2, 5, name)

-- Positive matrix: every launcher builder with its exact combination is eligible.
example : builderEligible ids (facts 6 .channelFlowCreate (flowFq 6)) = true := by decide
example : builderEligible ids (facts 7 .callbackFlowCreate (flowFq 7)) = true := by decide
example : builderEligible ids (facts 8 .none (channelsFq 8)) = true := by decide
example : builderEligible ids (facts 9 .none (channelsFq 9)) = true := by decide
example : builderEligible ids (facts 10 .testRunBlocking (testFq 10)) = true := by decide

-- produce and actor ignore the external link entirely.
example : builderEligible ids (facts 8 .other (channelsFq 8)) = true := by decide
example : builderEligible ids (facts 9 .testRunBlocking (channelsFq 9)) = true := by decide

-- The imported-stdlib provenance path substitutes for a missing file origin.
example : builderEligible ids { facts 8 .none (channelsFq 8) with hasFile := false, importedStdlib := true } = true := by decide

-- Lambda shape gates the marking but not the eligibility.
example : marksLauncherLambda ids (facts 6 .channelFlowCreate (flowFq 6)) true = true := by decide
example : marksLauncherLambda ids (facts 6 .channelFlowCreate (flowFq 6)) false = false := by decide
example : marksLauncherLambda ids (facts 8 .none (channelsFq 8)) false = false := by decide

-- Same-named user functions are never marked: the file origin is not the
-- bundled stdlib even though the name, fully qualified name, and link match.
example : builderEligible ids { facts 6 .channelFlowCreate (flowFq 6) with fileBundledStdlib := false } = false := by decide
example : marksLauncherLambda ids { facts 6 .channelFlowCreate (flowFq 6) with fileBundledStdlib := false } true = false := by decide
example : builderEligible ids { facts 8 .none (channelsFq 8) with hasFile := false, importedStdlib := false } = false := by decide

-- Wrong or missing external links disqualify the link-checked callees.
example : builderEligible ids (facts 6 .none (flowFq 6)) = false := by decide
example : builderEligible ids (facts 6 .callbackFlowCreate (flowFq 6)) = false := by decide
example : builderEligible ids (facts 7 .channelFlowCreate (flowFq 7)) = false := by decide
example : builderEligible ids (facts 10 .none (testFq 10)) = false := by decide
example : builderEligible ids (facts 10 .other (testFq 10)) = false := by decide

-- Wrong fully qualified name shapes disqualify every callee.
example : builderEligible ids { facts 6 .channelFlowCreate (flowFq 6) with fqLength := 5 } = false := by decide
example : builderEligible ids { facts 6 .channelFlowCreate (flowFq 6) with fqLength := 3 } = false := by decide
example : builderEligible ids (facts 6 .channelFlowCreate (channelsFq 6)) = false := by decide
example : builderEligible ids (facts 8 .none (flowFq 8)) = false := by decide
example : builderEligible ids (facts 6 .channelFlowCreate (1, 2, 3, 7)) = false := by decide
example : builderEligible ids (facts 6 .channelFlowCreate (9, 2, 3, 6)) = false := by decide

-- Kind and provenance gates.
example : builderEligible ids { facts 6 .channelFlowCreate (flowFq 6) with kindIsFunction := false } = false := by decide
example : builderEligible ids { facts 6 .channelFlowCreate (flowFq 6) with sourceBacked := false } = false := by decide

-- Names outside the launcher vocabulary never match.
example : builderEligible ids (facts 99 .channelFlowCreate (flowFq 99)) = false := by decide
example : classifyCallee ids 99 = .other := by decide
example : classifyCallee ids 6 = .channelFlow := by decide
example : classifyCallee ids 10 = .runTest := by decide

end ParserProofs.Tests.CoroutineLauncherLambda

end

section

/- Original module: CoroutineSuspensionAndRootCases. -/

section
set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.GCFrameExitPlan

example : frameExitEvents = [.frameExit, .returnValue] := rfl
example : (plan true false false).events = [.frameExit, .returnValue] := rfl
example : (plan false true true).events = [.frameExit, .returnValue] := rfl
example : (plan true false false).rootFrameExitCount = 1 := rfl
example : (plan false false false).rootFrameExitCount = 0 := rfl

end ParserProofs.GCFrameExitPlan
end

section
namespace ParserProofs.GCRootClearance

example : clearancePlan [0, 1, 2] #[false, true, false] #[0, 1, 2] 3 = [0, 2] := by decide
example : clearancePlan [0, 1] #[false, false] #[0, 1] 2 = [0, 1] := by decide
example : clearancePlan [0, 1] #[false, false] #[0, 2] 2 = [0] := by decide
example : clearancePlan [1] #[false, false] #[0] 2 = [] := by decide

end ParserProofs.GCRootClearance
end

section
namespace ParserProofs.GCRootFramePlan

example : parameterSlot 0 = 0 := rfl
example : parameterSlot 2 = 2 := rfl
example : expressionSlot 3 0 = 3 := rfl
example : expressionSlot 3 2 = 5 := rfl
example : slotCount 3 2 = 5 := rfl
example : acceptsInstruction 6 1 = true := rfl
example : acceptsInstruction 7 3 = true := rfl
example : acceptsInstruction 10 5 = true := rfl
example : acceptsInstruction 11 0 = false := rfl
example : acceptsInstruction 20 1 = true := rfl

end ParserProofs.GCRootFramePlan
end

end

section
namespace ParserProofs.Tests.SuspensionContexts

open ParserProofs.SuspensionContexts

private def inlinePlain : LambdaFacts := { suppliesSuspension := false, inheritsInline := true }
private def nonInlinePlain : LambdaFacts := { suppliesSuspension := false, inheritsInline := false }
private def suspendInline : LambdaFacts := { suppliesSuspension := true, inheritsInline := true }
private def suspendNonInline : LambdaFacts := { suppliesSuspension := true, inheritsInline := false }

example : allowsSuspension true [] = true := by decide
example : allowsSuspension false [] = false := by decide
example : allowsSuspension true [inlinePlain] = true := by decide
example : allowsSuspension false [inlinePlain] = false := by decide
example : allowsSuspension true [nonInlinePlain] = false := by decide
example : allowsSuspension false [nonInlinePlain, suspendInline] = true := by decide
example : allowsSuspension true [suspendNonInline, nonInlinePlain] = false := by decide
example : allowsSuspension false [nonInlinePlain, inlinePlain, suspendNonInline, inlinePlain] = true := by decide
example : allowsSuspension true [suspendInline, inlinePlain, nonInlinePlain, inlinePlain] = false := by decide

end ParserProofs.Tests.SuspensionContexts

end

end

section

/- Original module: FlowBuilderToOwnership. -/

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Tests.FlowBuilderRewritePlan

private def baseInput : ParserProofs.FlowBuilderRewriteInput := {
  callee := .other
  hasSymbol := false
  symbolResolved := false
  symbolSynthetic := false
  symbolSourceBacked := false
  externalLink := .none
  argumentCount := 1
  hasResult := true
}

example : ParserProofs.flowBuilderSelectedBridge { baseInput with callee := .flow } = .flow := by
  rfl

example : ParserProofs.flowBuilderSelectedBridge { baseInput with callee := .channelFlow } = .none := by
  rfl

example : ParserProofs.flowBuilderSelectedBridge {
    baseInput with
    callee := .channelFlow
    hasSymbol := true
    symbolResolved := true
    symbolSynthetic := false
    symbolSourceBacked := true
    externalLink := .channelFlowBridge
  } = .channelFlow := by
  rfl

example : ParserProofs.flowBuilderSelectedBridge {
    baseInput with
    callee := .callbackFlow
    hasSymbol := true
    symbolResolved := true
    symbolSynthetic := false
    symbolSourceBacked := true
    externalLink := .callbackFlowBridge
  } = .callbackFlow := by
  rfl

example : ParserProofs.flowBuilderSelectedBridge {
    baseInput with
    callee := .channelFlow
    hasSymbol := true
    symbolResolved := true
    externalLink := .callbackFlowBridge
  } = .none := by
  rfl

example : ParserProofs.flowBuilderSelectedBridge {
    baseInput with
    callee := .flow
    hasSymbol := true
    symbolResolved := true
    symbolSynthetic := false
  } = .none := by
  rfl

example : ParserProofs.flowBuilderSelectedBridge {
    baseInput with
    callee := .flow
    hasSymbol := true
    symbolResolved := true
    symbolSynthetic := true
    symbolSourceBacked := true
    externalLink := .none
  } = .none := by
  rfl

example : ParserProofs.flowBuilderSelectedBridge { baseInput with callee := .channelFlowBridge } = .channelFlow := by
  rfl

example : ParserProofs.flowBuilderSelectedBridge { baseInput with callee := .callbackFlowBridge } = .callbackFlow := by
  rfl

example : ParserProofs.flowBuilderSelectedBridge { baseInput with callee := .channelFlowBridge, argumentCount := 2 } = .none := by
  rfl

example : ParserProofs.flowBuilderSelectedBridge { baseInput with callee := .flow, argumentCount := 0 } = .none := by
  rfl

example : (ParserProofs.flowBuilderRewriteDecision { baseInput with callee := .flow }).trackResultAsFlow = true := by
  rfl

example : (ParserProofs.flowBuilderRewriteDecision {
    baseInput with callee := .flow, hasResult := false
  }).trackResultAsFlow = false := by
  rfl

end ParserProofs.Tests.FlowBuilderRewritePlan
end

section
namespace ParserProofs.Tests.FlowHandleConsumePlan

open ParserProofs.FlowHandleConsumePlan

example : plan {
    isSymbolBacked := true
    remainingConsumes := some 2
    isLiveAfter := true
  } = {
    retainForConsume := true
    updatedRemainingConsumes := none
    releaseAfterConsume := true
  } := by decide

example : plan {
    isSymbolBacked := false
    remainingConsumes := some 2
    isLiveAfter := true
  } = {
    retainForConsume := false
    updatedRemainingConsumes := some 1
    releaseAfterConsume := false
  } := by decide

example : plan {
    isSymbolBacked := false
    remainingConsumes := some 1
    isLiveAfter := true
  } = {
    retainForConsume := false
    updatedRemainingConsumes := some 0
    releaseAfterConsume := false
  } := by decide

example : plan {
    isSymbolBacked := false
    remainingConsumes := some 1
    isLiveAfter := false
  } = {
    retainForConsume := false
    updatedRemainingConsumes := some 0
    releaseAfterConsume := true
  } := by decide

example : plan {
    isSymbolBacked := false
    remainingConsumes := none
    isLiveAfter := false
  } = {
    retainForConsume := false
    updatedRemainingConsumes := none
    releaseAfterConsume := false
  } := by decide

example : plan {
    isSymbolBacked := false
    remainingConsumes := some 0
    isLiveAfter := false
  } = {
    retainForConsume := false
    updatedRemainingConsumes := none
    releaseAfterConsume := false
  } := by decide

end ParserProofs.Tests.FlowHandleConsumePlan
end

section
namespace ParserProofs.Tests.FlowOwnershipPlan

open ParserProofs.FlowOwnershipPlan

example :
    eligibleRootPositions #[{ root := 0, aliases := #[0, 1, 2] }] #[] #[] = #[0] := by
  simp [eligibleRootPositions]

example :
    eligibleRootPositions #[{ root := 0, aliases := #[0, 1, 2] }] #[2] #[] = #[] := by
  simp +decide [eligibleRootPositions]

example :
    eligibleRootPositions #[{ root := 0, aliases := #[0, 1, 2] }] #[]
      #[{ familyIndex := 0, values := #[2] }] = #[] := by
  simp +decide [eligibleRootPositions]

example :
    eligibleRootPositions #[{ root := 0, aliases := #[0, 1, 2] }] #[]
      #[{ familyIndex := 0, values := #[0] }] = #[0] := by
  simp +decide [eligibleRootPositions]

example :
    eligibleRootPositions #[
      { root := 0, aliases := #[0, 1] },
      { root := 2, aliases := #[2, 3] }
    ] #[1] #[{ familyIndex := 1, values := #[3] }] = #[] := by
  simp +decide [eligibleRootPositions, List.range']

end ParserProofs.Tests.FlowOwnershipPlan
end

end

section

/- Original module: BroadcastChannelPropertyGetterDispatch. -/

namespace ParserProofs.Tests.BroadcastChannelPropertyGetterDispatch

open ParserProofs.BroadcastChannelPropertyGetterDispatch

def validInput : Input := {
  receiverSymbol := some 10
  broadcastChannelSymbol := some 10
  ownerKind := .interface
  propertyKind := .property
  calleeKind := .property
  propertyRuntimeBridge := true
  accessorRuntimeBridge := false
  getterSlot := some 4
  extensionGetterSymbol := some 20
  syntheticGetterSymbol := 30
  interfaceTypeID := 40
}

example : plan validInput = some {
    getterSymbol := 20
    interfaceTypeID := 40
    methodSlot := 4
    usesExtensionGetter := true
  } := by rfl

example : (plan { validInput with extensionGetterSymbol := none }) = some {
    getterSymbol := 30
    interfaceTypeID := 40
    methodSlot := 4
    usesExtensionGetter := false
  } := by rfl

example : plan { validInput with receiverSymbol := some 11 } = none := by rfl
example : plan { validInput with ownerKind := .other } = none := by rfl
example : plan { validInput with propertyKind := .other } = none := by rfl
example : plan { validInput with calleeKind := .setterAccessor } = none := by rfl
example : plan { validInput with propertyRuntimeBridge := false, accessorRuntimeBridge := false } = none := by rfl
example : plan { validInput with getterSlot := none } = none := by rfl

end ParserProofs.Tests.BroadcastChannelPropertyGetterDispatch

end
