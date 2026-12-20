set_option warningAsError true

namespace ParserProofs

inductive SequenceAsSequenceStaticKind where
  | unknown
  | list
  | set
  | map
  | array
  | sequence
  | string
  deriving DecidableEq, Repr

inductive SequenceAsSequenceAction where
  | notApplicable
  | deferToSource
  | arrayBridge
  | listBridge
  | preserveUnboundCall
  | preserveResolvedCall
  | preserveResolvedUnlinkedCall
  deriving DecidableEq, Repr

structure SequenceAsSequenceInput where
  isAsSequence : Bool
  argumentCount : Nat
  receiverHasTrackedClassification : Bool
  receiverArrayTracked : Bool
  receiverListTracked : Bool
  receiverStaticKind : SequenceAsSequenceStaticKind
  sourceBackedSymbol : Bool
  receiverRuntimeBox : Bool
  symbolResolved : Bool
  externalLinkNameIsEmpty : Bool
  resultExists : Bool
  deriving DecidableEq, Repr

def sequenceAsSequenceAction (input : SequenceAsSequenceInput) : SequenceAsSequenceAction :=
  if !input.isAsSequence || input.argumentCount != 1 then
    .notApplicable
  else if input.sourceBackedSymbol && !input.receiverRuntimeBox then
    .deferToSource
  else if input.receiverArrayTracked ||
      (!input.receiverHasTrackedClassification && input.receiverStaticKind == .array) then
    .arrayBridge
  else if input.receiverListTracked ||
      (!input.receiverHasTrackedClassification && input.receiverStaticKind == .list) then
    .listBridge
  else if !input.symbolResolved then
    .preserveUnboundCall
  else if input.externalLinkNameIsEmpty then
    .preserveResolvedUnlinkedCall
  else
    .preserveResolvedCall

def shouldTrackSequenceAsSequenceResult (input : SequenceAsSequenceInput) : Bool :=
  input.resultExists &&
    (sequenceAsSequenceAction input == .arrayBridge ||
     sequenceAsSequenceAction input == .listBridge)

def shouldTrackAsSequenceReceiverStaticKind (input : SequenceAsSequenceInput) : Bool :=
  input.isAsSequence && input.argumentCount == 1 &&
    !(input.sourceBackedSymbol && !input.receiverRuntimeBox) &&
    !input.receiverHasTrackedClassification &&
    input.receiverStaticKind != .unknown

def sequenceAsSequenceBaseInput : SequenceAsSequenceInput := {
  isAsSequence := false
  argumentCount := 0
  receiverHasTrackedClassification := false
  receiverArrayTracked := false
  receiverListTracked := false
  receiverStaticKind := .unknown
  sourceBackedSymbol := false
  receiverRuntimeBox := false
  symbolResolved := false
  externalLinkNameIsEmpty := false
  resultExists := false
}

theorem unresolved_static_array_uses_array_bridge :
    sequenceAsSequenceAction {
      sequenceAsSequenceBaseInput with
      isAsSequence := true
      argumentCount := 1
      receiverStaticKind := .array
      resultExists := true
    } = .arrayBridge := by
  decide +kernel

theorem tracked_list_handle_uses_list_bridge :
    sequenceAsSequenceAction {
      sequenceAsSequenceBaseInput with
      isAsSequence := true
      argumentCount := 1
      receiverHasTrackedClassification := true
      receiverListTracked := true
      resultExists := true
    } = .listBridge := by
  decide +kernel

theorem array_handle_precedes_list_handle :
    sequenceAsSequenceAction {
      sequenceAsSequenceBaseInput with
      isAsSequence := true
      argumentCount := 1
      receiverHasTrackedClassification := true
      receiverArrayTracked := true
      receiverListTracked := true
    } = .arrayBridge := by
  decide +kernel

theorem source_backed_as_sequence_stays_on_source_path :
    sequenceAsSequenceAction {
      sequenceAsSequenceBaseInput with
      isAsSequence := true
      argumentCount := 1
      receiverStaticKind := .array
      sourceBackedSymbol := true
    } = .deferToSource := by
  decide +kernel

theorem source_backed_sequence_receiver_stays_on_source_path :
    sequenceAsSequenceAction {
      sequenceAsSequenceBaseInput with
      isAsSequence := true
      argumentCount := 1
      receiverStaticKind := .sequence
      sourceBackedSymbol := true
    } = .deferToSource := by
  decide +kernel

theorem same_named_unbound_method_does_not_create_runtime_sequence :
    shouldTrackSequenceAsSequenceResult {
      sequenceAsSequenceBaseInput with
      isAsSequence := true
      argumentCount := 1
      resultExists := true
    } = false := by
  decide +kernel

theorem bridge_result_is_tracked_as_sequence :
    shouldTrackSequenceAsSequenceResult {
      sequenceAsSequenceBaseInput with
      isAsSequence := true
      argumentCount := 1
      receiverStaticKind := .list
      resultExists := true
    } = true := by
  decide +kernel

theorem bridge_without_result_has_no_sequence_slot :
    shouldTrackSequenceAsSequenceResult {
      sequenceAsSequenceBaseInput with
      isAsSequence := true
      argumentCount := 1
      receiverStaticKind := .array
    } = false := by
  decide +kernel

end ParserProofs
