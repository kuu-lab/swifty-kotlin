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
import Std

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
  cases classifyCallee ids facts.symbolName <;> simp [hfq]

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
