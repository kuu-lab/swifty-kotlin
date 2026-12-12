/-
Record-shaped coroutine launcher lambda verdict for the generated word
binding. One row per call argument: the builder facts are repeated per row and
the per-argument lambda shape decides whether that argument is marked.
-/
import ParserProofs.CoroutineLauncherLambda

namespace ParserProofs.Runtime.CoroutineLauncherLambda

open ParserProofs.CoroutineLauncherLambda

structure LauncherInput where
  symbolName : UInt64
  kindIsFunction : Bool
  sourceBacked : Bool
  hasFile : Bool
  fileBundledStdlib : Bool
  importedStdlib : Bool
  externalLink : UInt64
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

private def decodeLink (tag : UInt64) : LauncherLink :=
  match tag.toNat with
  | 0 => .none
  | 1 => .channelFlowCreate
  | 2 => .callbackFlowCreate
  | 3 => .testRunBlocking
  | _ => .other

-- @describe word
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
    link := decodeLink input.externalLink
    fqLength := input.fqLength
    fq0 := input.fq0
    fq1 := input.fq1
    fq2 := input.fq2
    fq3 := input.fq3
  }
  ⟨builderEligible ids facts, marksLauncherLambda ids facts input.argIsLambdaLiteral⟩

end ParserProofs.Runtime.CoroutineLauncherLambda
