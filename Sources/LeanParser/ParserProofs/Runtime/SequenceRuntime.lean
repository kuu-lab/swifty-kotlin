import ParserProofs.Sequence

set_option warningAsError true

namespace ParserProofs.Runtime.SequenceBuilderCallRewritePlan

structure Input where
  callKind : UInt64
  argumentCount : UInt64
  fqNameCount : UInt64
  fqName0 : UInt64
  fqName1 : UInt64
  fqName2 : UInt64
  fqName3 : UInt64
  expectedFQName0 : UInt64
  expectedFQName1 : UInt64
  expectedFQName2 : UInt64
  expectedFQName3 : UInt64
  isSuspend : Bool
  canBoxYieldValue : Bool

structure Verdict where
  action : UInt64
  boxYieldValue : Bool
  canThrow : Bool

-- @describe word ParserProofs.Runtime.SequenceBuilderCallRewritePlan.run
def run (input : Input) : Verdict :=
  let plan := ParserProofs.sequenceBuilderCallPlan {
    callKind := input.callKind.toNat
    argumentCount := input.argumentCount.toNat
    fqNameCount := input.fqNameCount.toNat
    fqName0 := input.fqName0.toNat
    fqName1 := input.fqName1.toNat
    fqName2 := input.fqName2.toNat
    fqName3 := input.fqName3.toNat
    expectedFQName0 := input.expectedFQName0.toNat
    expectedFQName1 := input.expectedFQName1.toNat
    expectedFQName2 := input.expectedFQName2.toNat
    expectedFQName3 := input.expectedFQName3.toNat
    isSuspend := input.isSuspend
    canBoxYieldValue := input.canBoxYieldValue
  }
  ⟨UInt64.ofNat plan.action, plan.boxYieldValue, plan.canThrow⟩

end ParserProofs.Runtime.SequenceBuilderCallRewritePlan

namespace ParserProofs.Runtime.SequenceBuilderElementTypeScan

structure Input where
  words : Array UInt64
  builder : UInt64

structure Result where
  valid : Bool
  elementTypes : Array UInt64

-- @describe word ParserProofs.Runtime.SequenceBuilderElementTypeScan.run
def run (input : Input) : Result :=
  match ParserProofs.SequenceBuilderExtensionElementTypes.decodeEvents (input.words.toList.map UInt64.toNat) with
  | some events =>
    ⟨true, (ParserProofs.SequenceBuilderExtensionElementTypes.sequenceBuilderElementTypes input.builder.toNat events).map UInt64.ofNat |>.toArray⟩
  | none => ⟨false, #[]⟩

end ParserProofs.Runtime.SequenceBuilderElementTypeScan

namespace ParserProofs.Runtime.SequenceFlatMapPlan

structure SequenceFlatMapInput where
  operation : UInt8
  callbackForm : UInt8
  receiverIsSequence : Bool
  receiverIsArray : Bool
  isSequenceStdlibFunction : Bool

structure SequenceFlatMapResult where
  action : ParserProofs.SequenceFlatMapPlan.Action
  resultIsSequence : Bool

-- @describe scalar ParserProofs.Runtime.SequenceFlatMapPlan.run
def run (input : SequenceFlatMapInput) : SequenceFlatMapResult :=
  let semantic : ParserProofs.SequenceFlatMapPlan.Input := {
    operation := input.operation
    callbackForm := input.callbackForm
    receiverIsSequence := input.receiverIsSequence
    receiverIsArray := input.receiverIsArray
    isSequenceStdlibFunction := input.isSequenceStdlibFunction
  }
  {
    action := ParserProofs.SequenceFlatMapPlan.action semantic
    resultIsSequence := ParserProofs.SequenceFlatMapPlan.propagatesSequenceResult semantic
  }

end ParserProofs.Runtime.SequenceFlatMapPlan

namespace ParserProofs.Runtime.SequencePlusMinusPlan

structure DecisionInput where
  operation : ParserProofs.SequencePlusMinusOperation
  receiverIsTracked : Bool
  argument : ParserProofs.SequencePlusMinusArgument
  hasResult : Bool

structure DecisionResult where
  action : ParserProofs.SequencePlusMinusAction
  tracksSequenceResult : Bool

-- @describe scalar ParserProofs.Runtime.SequencePlusMinusPlan.run
def run (input : DecisionInput) : DecisionResult :=
  let plan := ParserProofs.selectSequencePlusMinusPlan
    input.receiverIsTracked input.operation input.argument input.hasResult
  {
    action := plan.action
    tracksSequenceResult := plan.tracksSequenceResult
  }

end ParserProofs.Runtime.SequencePlusMinusPlan

/-
Record-shaped branch-merge Sequence provenance resolution for the generated
scalar binding. The input is the raw `ClassificationFacts` bit mask of one
expression slot; the output is the same mask with a contradictory
RuntimeSequenceBox / source-object pair cleared.
-/

namespace ParserProofs.Runtime.SequenceProvenanceResolution

structure Input where
  facts : UInt32

structure Result where
  resolvedFacts : UInt32

-- @describe scalar ParserProofs.Runtime.SequenceProvenanceResolution.run
def run (input : Input) : Result :=
  ⟨(ParserProofs.SequenceProvenanceFacts.resolveProvenance input.facts.toNat).toUInt32⟩

end ParserProofs.Runtime.SequenceProvenanceResolution

/-
Record-shaped Sequence runtime-representation decision for the generated
scalar binding. The input is the raw `ClassificationFacts` bit mask of one
expression slot; the output is the representation tag (runtimeBox 0,
sourceObject 1, notSequence 2, unknown 3).
-/

namespace ParserProofs.Runtime.SequenceRepresentationDecision

structure Input where
  facts : UInt32

structure Result where
  representation : UInt8

-- @describe scalar ParserProofs.Runtime.SequenceRepresentationDecision.run
def run (input : Input) : Result :=
  ⟨ParserProofs.SequenceProvenanceFacts.representationTag input.facts.toNat⟩

end ParserProofs.Runtime.SequenceRepresentationDecision

namespace ParserProofs.Runtime.SequenceTerminalPlan

structure Input where
  names : ByteArray
  hasResolvedSymbol : UInt64
  isFunctionSymbol : UInt64
  sourceBackedSymbol : UInt64
  hasReceiver : UInt64
  receiverKind : UInt64
  argumentCount : UInt64

structure Result where
  words : Array UInt64

private def boolOf (value : UInt64) : Bool := value != 0

private def receiverOf (kind : UInt64) : ParserProofs.SequenceTerminalPlan.ReceiverRepresentation :=
  if kind == 1 then .runtimeBox
  else if kind == 2 then .sourceObject
  else if kind == 0 then .notSequence
  else .unknown

-- @describe word ParserProofs.Runtime.SequenceTerminalPlan.run
def run (input : Input) : Result :=
  let semantic : ParserProofs.SequenceTerminalPlan.Input := {
    names := input.names.data.toList
    hasResolvedSymbol := boolOf input.hasResolvedSymbol
    isFunctionSymbol := boolOf input.isFunctionSymbol
    sourceBackedSymbol := boolOf input.sourceBackedSymbol
    hasReceiver := boolOf input.hasReceiver
    receiver := receiverOf input.receiverKind
    argumentCount := input.argumentCount.toNat
  }
  ⟨ParserProofs.SequenceTerminalPlan.encodeDecision semantic⟩

end ParserProofs.Runtime.SequenceTerminalPlan
