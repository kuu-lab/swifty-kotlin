import ParserProofs.CoroutineLauncherLambda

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
example : builderEligible ids (facts 6 .channelFlowCreate (flowFq 6)) = true := by native_decide
example : builderEligible ids (facts 7 .callbackFlowCreate (flowFq 7)) = true := by native_decide
example : builderEligible ids (facts 8 .none (channelsFq 8)) = true := by native_decide
example : builderEligible ids (facts 9 .none (channelsFq 9)) = true := by native_decide
example : builderEligible ids (facts 10 .testRunBlocking (testFq 10)) = true := by native_decide

-- produce and actor ignore the external link entirely.
example : builderEligible ids (facts 8 .other (channelsFq 8)) = true := by native_decide
example : builderEligible ids (facts 9 .testRunBlocking (channelsFq 9)) = true := by native_decide

-- The imported-stdlib provenance path substitutes for a missing file origin.
example : builderEligible ids { facts 8 .none (channelsFq 8) with hasFile := false, importedStdlib := true } = true := by native_decide

-- Lambda shape gates the marking but not the eligibility.
example : marksLauncherLambda ids (facts 6 .channelFlowCreate (flowFq 6)) true = true := by native_decide
example : marksLauncherLambda ids (facts 6 .channelFlowCreate (flowFq 6)) false = false := by native_decide
example : marksLauncherLambda ids (facts 8 .none (channelsFq 8)) false = false := by native_decide

-- Same-named user functions are never marked: the file origin is not the
-- bundled stdlib even though the name, fully qualified name, and link match.
example : builderEligible ids { facts 6 .channelFlowCreate (flowFq 6) with fileBundledStdlib := false } = false := by native_decide
example : marksLauncherLambda ids { facts 6 .channelFlowCreate (flowFq 6) with fileBundledStdlib := false } true = false := by native_decide
example : builderEligible ids { facts 8 .none (channelsFq 8) with hasFile := false, importedStdlib := false } = false := by native_decide

-- Wrong or missing external links disqualify the link-checked callees.
example : builderEligible ids (facts 6 .none (flowFq 6)) = false := by native_decide
example : builderEligible ids (facts 6 .callbackFlowCreate (flowFq 6)) = false := by native_decide
example : builderEligible ids (facts 7 .channelFlowCreate (flowFq 7)) = false := by native_decide
example : builderEligible ids (facts 10 .none (testFq 10)) = false := by native_decide
example : builderEligible ids (facts 10 .other (testFq 10)) = false := by native_decide

-- Wrong fully qualified name shapes disqualify every callee.
example : builderEligible ids { facts 6 .channelFlowCreate (flowFq 6) with fqLength := 5 } = false := by native_decide
example : builderEligible ids { facts 6 .channelFlowCreate (flowFq 6) with fqLength := 3 } = false := by native_decide
example : builderEligible ids (facts 6 .channelFlowCreate (channelsFq 6)) = false := by native_decide
example : builderEligible ids (facts 8 .none (flowFq 8)) = false := by native_decide
example : builderEligible ids (facts 6 .channelFlowCreate (1, 2, 3, 7)) = false := by native_decide
example : builderEligible ids (facts 6 .channelFlowCreate (9, 2, 3, 6)) = false := by native_decide

-- Kind and provenance gates.
example : builderEligible ids { facts 6 .channelFlowCreate (flowFq 6) with kindIsFunction := false } = false := by native_decide
example : builderEligible ids { facts 6 .channelFlowCreate (flowFq 6) with sourceBacked := false } = false := by native_decide

-- Names outside the launcher vocabulary never match.
example : builderEligible ids (facts 99 .channelFlowCreate (flowFq 99)) = false := by native_decide
example : classifyCallee ids 99 = .other := by native_decide
example : classifyCallee ids 6 = .channelFlow := by native_decide
example : classifyCallee ids 10 = .runTest := by native_decide

end ParserProofs.Tests.CoroutineLauncherLambda
