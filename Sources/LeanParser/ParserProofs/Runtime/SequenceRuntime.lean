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

namespace ParserProofs.Runtime.SequenceBuilderExtensionElementTypesFFI

@[export kswiftk_lean_sequence_builder_extension_element_types]
def fromWords (builder : Nat) (words : Array Nat) : IO (Array Nat) := do
  match ParserProofs.SequenceBuilderExtensionElementTypes.decodeEvents words.toList with
  | some events => pure (ParserProofs.SequenceBuilderExtensionElementTypes.sequenceBuilderElementTypes builder events).toArray
  | none => throw (IO.userError "Invalid sequence builder element inference input")

end ParserProofs.Runtime.SequenceBuilderExtensionElementTypesFFI

namespace ParserProofs.Runtime.SequenceFlatMapPlan

structure SequenceFlatMapInput where
  operation : UInt8
  callbackForm : UInt8
  receiverIsSequence : UInt8
  receiverIsArray : UInt8
  isSequenceStdlibFunction : UInt8

structure SequenceFlatMapResult where
  action : UInt8
  resultIsSequence : UInt8

private def boolOf (tag : UInt8) : Bool := tag != 0

private def actionTag : ParserProofs.SequenceFlatMapPlan.Action → UInt8
  | .preserve => 0
  | .unpackPackedFunctionValue => 1
  | .useExpandedCalleeEnvironment => 2

-- @describe scalar ParserProofs.Runtime.SequenceFlatMapPlan.run
def run (input : SequenceFlatMapInput) : SequenceFlatMapResult :=
  let semantic : ParserProofs.SequenceFlatMapPlan.Input := {
    operation := input.operation
    callbackForm := input.callbackForm
    receiverIsSequence := boolOf input.receiverIsSequence
    receiverIsArray := boolOf input.receiverIsArray
    isSequenceStdlibFunction := boolOf input.isSequenceStdlibFunction
  }
  let action := ParserProofs.SequenceFlatMapPlan.action semantic
  {
    action := actionTag action
    resultIsSequence := if ParserProofs.SequenceFlatMapPlan.propagatesSequenceResult semantic then 1 else 0
  }

end ParserProofs.Runtime.SequenceFlatMapPlan

namespace ParserProofs.Runtime.SequencePlusMinusPlan

structure DecisionInput where
  operation : UInt8
  receiverIsTracked : UInt8
  argument : UInt8
  hasResult : UInt8

structure DecisionResult where
  action : UInt8
  tracksSequenceResult : UInt8

def operationFromTag (tag : UInt8) : Option ParserProofs.SequencePlusMinusOperation :=
  if tag == 0 then some .plus
  else if tag == 1 then some .plusElement
  else if tag == 2 then some .minus
  else if tag == 3 then some .minusElement
  else none

def argumentFromTag (tag : UInt8) : Option ParserProofs.SequencePlusMinusArgument :=
  if tag == 0 then some .element
  else if tag == 1 then some .sequence
  else if tag == 2 then some .list
  else if tag == 3 then some .array
  else if tag == 4 then some .set
  else if tag == 5 then some .map
  else none

def actionTag (action : ParserProofs.SequencePlusMinusAction) : UInt8 :=
  match action with
  | .notApplicable => 0
  | .plusCollection => 1
  | .plusSingleElement => 2
  | .plusElement => 3
  | .minusElement => 4
  | .preserveSourceCall => 5

-- @describe scalar ParserProofs.Runtime.SequencePlusMinusPlan.run
def run (input : DecisionInput) : DecisionResult :=
  let plan := match operationFromTag input.operation, argumentFromTag input.argument with
    | some operation, some argument =>
        ParserProofs.selectSequencePlusMinusPlan
          (input.receiverIsTracked != 0) operation argument (input.hasResult != 0)
    | _, _ => { action := .notApplicable, tracksSequenceResult := false }
  {
    action := actionTag plan.action
    tracksSequenceResult := if plan.tracksSequenceResult then 1 else 0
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
