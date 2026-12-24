
section

/- Original module: SequenceAccumulationToTerminal. -/

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.SequenceAccumulationRewritePlan

inductive Operation where
  | reduceIndexed
  | reduceIndexedOrNull
  deriving DecidableEq, Repr

inductive ClosureEnvironment where
  | synthesizeZero
  | forwardArgument
  deriving DecidableEq, Repr

structure Plan where
  operation : Operation
  closureEnvironment : ClosureEnvironment
  deriving DecidableEq, Repr

def operationOfCode : UInt8 → Option Operation
  | 1 => some .reduceIndexed
  | 2 => some .reduceIndexedOrNull
  | _ => none

def select (isTrackedRuntimeSequence : Bool) (operationCode : UInt8) (argumentCount : Nat) : Option Plan :=
  if !isTrackedRuntimeSequence then none
  else
    match operationOfCode operationCode, argumentCount with
    | some operation, 2 => some ⟨operation, .synthesizeZero⟩
    | some operation, 3 => some ⟨operation, .forwardArgument⟩
    | _, _ => none

theorem untracked_sequence_is_preserved (operationCode : UInt8) (argumentCount : Nat) :
    select false operationCode argumentCount = none := by
  simp [select]

theorem indexed_without_environment_selects_zero :
    select true 1 2 = some ⟨.reduceIndexed, .synthesizeZero⟩ := by
  rfl

theorem indexed_with_environment_forwards_argument :
    select true 1 3 = some ⟨.reduceIndexed, .forwardArgument⟩ := by
  rfl

theorem indexed_or_null_without_environment_selects_zero :
    select true 2 2 = some ⟨.reduceIndexedOrNull, .synthesizeZero⟩ := by
  rfl

theorem indexed_or_null_with_environment_forwards_argument :
    select true 2 3 = some ⟨.reduceIndexedOrNull, .forwardArgument⟩ := by
  rfl

theorem unsupported_operation_is_preserved (argumentCount : Nat) :
    select true 0 argumentCount = none := by
  simp [select, operationOfCode]

theorem unsupported_arity_is_preserved (operationCode : UInt8) :
    select true operationCode 4 = none := by
  simp [select]

end ParserProofs.SequenceAccumulationRewritePlan
end

section
namespace ParserProofs.SequencePipelineRewrite

inductive Operation where
  | take
  | drop
  | takeWhile
  | dropWhile
  deriving DecidableEq, Repr

inductive LambdaContext where
  | unused
  | empty
  | captured
  deriving DecidableEq, Repr

structure Input where
  symbolOperation : UInt8
  calleeOperation : UInt8
  hasSymbol : Bool
  sourceBacked : Bool
  runtimeBox : Bool
  receiverIsArray : Bool
  argumentCount : UInt8
  lambdaHasCapture : Bool
  hasThrownResult : Bool
  deriving DecidableEq, Repr

structure Decision where
  operation : Option Operation
  useRuntimeBridge : Bool
  lambdaContext : LambdaContext
  forwardThrownResult : Bool
  deriving DecidableEq, Repr

def operationOfCode : UInt8 → Option Operation
  | 1 => some .take
  | 2 => some .drop
  | 3 => some .takeWhile
  | 4 => some .dropWhile
  | _ => none

def operationCode : Option Operation → UInt8
  | none => 0
  | some .take => 1
  | some .drop => 2
  | some .takeWhile => 3
  | some .dropWhile => 4

def isCountOperation : Operation → Bool
  | .take | .drop => true
  | .takeWhile | .dropWhile => false

def acceptsArity (operation : Operation) (argumentCount : UInt8) : Bool :=
  if isCountOperation operation then argumentCount == 2
  else argumentCount == 2 || argumentCount == 3

def selectOperation (input : Input) : Option Operation :=
  operationOfCode (if input.hasSymbol then input.symbolOperation else input.calleeOperation)

def plan (input : Input) : Decision :=
  let operation := selectOperation input
  let useRuntimeBridge := match operation with
    | none => false
    | some operation =>
      input.runtimeBox &&
        (!input.sourceBacked || input.runtimeBox) &&
        !input.receiverIsArray &&
        acceptsArity operation input.argumentCount
  let lambdaContext := match operation, useRuntimeBridge with
    | some .takeWhile, true => if input.lambdaHasCapture then .captured else .empty
    | some .dropWhile, true => if input.lambdaHasCapture then .captured else .empty
    | _, _ => .unused
  let forwardThrownResult :=
    useRuntimeBridge && input.hasThrownResult &&
      (operation.map isCountOperation).getD false
  { operation, useRuntimeBridge, lambdaContext, forwardThrownResult }

theorem resolved_symbol_precedes_callee_name :
    selectOperation {
      symbolOperation := 1
      calleeOperation := 2
      hasSymbol := true
      sourceBacked := false
      runtimeBox := true
      receiverIsArray := false
      argumentCount := 2
      lambdaHasCapture := false
      hasThrownResult := true
    } = some .take := by decide

theorem unrelated_resolved_symbol_does_not_fall_back_to_callee :
    selectOperation {
      symbolOperation := 0
      calleeOperation := 1
      hasSymbol := true
      sourceBacked := false
      runtimeBox := true
      receiverIsArray := false
      argumentCount := 2
      lambdaHasCapture := false
      hasThrownResult := true
    } = none := by decide

theorem unknown_receiver_preserves_source_call :
    (plan {
      symbolOperation := 1
      calleeOperation := 1
      hasSymbol := true
      sourceBacked := true
      runtimeBox := false
      receiverIsArray := false
      argumentCount := 2
      lambdaHasCapture := false
      hasThrownResult := true
    }).useRuntimeBridge = false := by decide

theorem array_receiver_preserves_original_call :
    (plan {
      symbolOperation := 1
      calleeOperation := 1
      hasSymbol := false
      sourceBacked := false
      runtimeBox := true
      receiverIsArray := true
      argumentCount := 2
      lambdaHasCapture := false
      hasThrownResult := true
    }).useRuntimeBridge = false := by decide

theorem take_requires_receiver_and_count :
    (plan {
      symbolOperation := 1
      calleeOperation := 1
      hasSymbol := false
      sourceBacked := false
      runtimeBox := true
      receiverIsArray := false
      argumentCount := 3
      lambdaHasCapture := false
      hasThrownResult := true
    }).useRuntimeBridge = false := by decide

theorem predicate_accepts_default_mask_arity :
    (plan {
      symbolOperation := 3
      calleeOperation := 3
      hasSymbol := true
      sourceBacked := true
      runtimeBox := true
      receiverIsArray := false
      argumentCount := 3
      lambdaHasCapture := true
      hasThrownResult := false
    }).useRuntimeBridge = true := by decide

theorem captured_predicate_context_is_preserved :
    (plan {
      symbolOperation := 4
      calleeOperation := 4
      hasSymbol := true
      sourceBacked := false
      runtimeBox := true
      receiverIsArray := false
      argumentCount := 2
      lambdaHasCapture := true
      hasThrownResult := false
    }).lambdaContext = .captured := by decide

theorem empty_predicate_context_is_zero :
    (plan {
      symbolOperation := 3
      calleeOperation := 3
      hasSymbol := true
      sourceBacked := false
      runtimeBox := true
      receiverIsArray := false
      argumentCount := 2
      lambdaHasCapture := false
      hasThrownResult := false
    }).lambdaContext = .empty := by decide

theorem count_call_forwards_thrown_result :
    (plan {
      symbolOperation := 2
      calleeOperation := 2
      hasSymbol := true
      sourceBacked := true
      runtimeBox := true
      receiverIsArray := false
      argumentCount := 2
      lambdaHasCapture := false
      hasThrownResult := true
    }).forwardThrownResult = true := by decide

theorem predicate_call_does_not_forward_creation_throw_slot :
    (plan {
      symbolOperation := 3
      calleeOperation := 3
      hasSymbol := true
      sourceBacked := false
      runtimeBox := true
      receiverIsArray := false
      argumentCount := 2
      lambdaHasCapture := true
      hasThrownResult := true
    }).forwardThrownResult = false := by decide

end ParserProofs.SequencePipelineRewrite
end

section
namespace ParserProofs.SequenceTerminalRewrite

inductive Operation where
  | toList
  | reversed
  | asReversed
  | unknown
  deriving DecidableEq

inductive Action where
  | none
  | sequenceToList
  | arrayToList
  | rangeToList
  | charRangeToList
  | rangeReversed
  deriving DecidableEq

structure ReceiverFacts where
  sequenceReceiver : Bool := false
  arrayReceiver : Bool := false
  rangeReceiver : Bool := false
  ulongRangeReceiver : Bool := false
  charRangeReceiver : Bool := false
  deriving DecidableEq

structure Result where
  action : Action
  trackList : Bool
  trackRange : Bool
  trackCharRange : Bool
  deriving DecidableEq

def noRewrite : Result := ⟨.none, false, false, false⟩

def plan (operation : Operation) (receiver : ReceiverFacts) : Result :=
  match operation with
  | .toList =>
    if receiver.arrayReceiver then ⟨.arrayToList, true, false, false⟩
    else if receiver.sequenceReceiver then ⟨.sequenceToList, true, false, false⟩
    else if receiver.rangeReceiver && !receiver.ulongRangeReceiver then
      if receiver.charRangeReceiver then ⟨.charRangeToList, true, false, false⟩
      else ⟨.rangeToList, true, false, false⟩
    else noRewrite
  | .reversed =>
    if receiver.rangeReceiver && !receiver.ulongRangeReceiver then
      ⟨.rangeReversed, false, true, receiver.charRangeReceiver⟩
    else noRewrite
  | .asReversed | .unknown => noRewrite

theorem arrayPrecedesSequence (receiver : ReceiverFacts) :
    (plan .toList { receiver with arrayReceiver := true }).action = .arrayToList := by
  simp [plan]

theorem sequenceToListTracksList :
    plan .toList { sequenceReceiver := true } = ⟨.sequenceToList, true, false, false⟩ := by
  rfl

theorem arrayToListTracksList :
    plan .toList { arrayReceiver := true } = ⟨.arrayToList, true, false, false⟩ := by
  rfl

theorem unsignedRangeToListFallsThrough :
    plan .toList { rangeReceiver := true, ulongRangeReceiver := true } = noRewrite := by
  rfl

theorem charRangeUsesCharacterConversion :
    plan .toList { rangeReceiver := true, charRangeReceiver := true } =
      ⟨.charRangeToList, true, false, false⟩ := by
  rfl

theorem ordinaryRangeUsesRangeConversion :
    plan .toList { rangeReceiver := true } = ⟨.rangeToList, true, false, false⟩ := by
  rfl

theorem unsignedRangeReversedFallsThrough :
    plan .reversed { rangeReceiver := true, ulongRangeReceiver := true } = noRewrite := by
  rfl

theorem characterRangeReversePreservesKind :
    plan .reversed { rangeReceiver := true, charRangeReceiver := true } =
      ⟨.rangeReversed, false, true, true⟩ := by
  rfl

theorem ordinaryRangeReverseTracksRange :
    plan .reversed { rangeReceiver := true } = ⟨.rangeReversed, false, true, false⟩ := by
  rfl

theorem asReversedFallsThrough (receiver : ReceiverFacts) :
    plan .asReversed receiver = noRewrite := by
  rfl

end ParserProofs.SequenceTerminalRewrite
end

end

section

/- Original module: SequenceAsSequenceDecision. -/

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

end

section

/- Original module: WindowedTransformBridgePlan. -/

namespace ParserProofs

structure WindowedTransformBridgePlan where
  callableIndex : Nat
  stepArgumentIndex : Option Nat
  partialWindowsArgumentIndex : Option Nat
  closureArgumentIndex : Option Nat
  deriving DecidableEq, Repr

def rightmostWindowedCallableIndex (callableFlags : Array Bool) : Option Nat :=
  (List.range callableFlags.size).reverse.find? fun index =>
    index > 0 && callableFlags.getD index false

def planWindowedTransformBridge (callableFlags : Array Bool) : Option WindowedTransformBridgePlan :=
  match rightmostWindowedCallableIndex callableFlags with
  | none => none
  | some callableIndex =>
      if callableIndex <= 3 then
        some {
          callableIndex := callableIndex
          stepArgumentIndex := if callableIndex >= 2 then some 1 else none
          partialWindowsArgumentIndex := if callableIndex >= 3 then some 2 else none
          closureArgumentIndex :=
            if callableIndex + 1 < callableFlags.size then some (callableIndex + 1) else none
        }
      else none

end ParserProofs

end
