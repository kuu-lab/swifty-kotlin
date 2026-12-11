namespace ParserProofs.SequenceFlatMapPlan

inductive Operation where
  | flatMap
  | flatMapIndexed
  deriving DecidableEq, Repr

inductive CallbackForm where
  | packedFunctionValue
  | expandedCalleeEnvironment
  deriving DecidableEq, Repr

inductive Action where
  | preserve
  | unpackPackedFunctionValue
  | useExpandedCalleeEnvironment
  deriving DecidableEq, Repr

structure Input where
  operation : UInt8
  callbackForm : UInt8
  receiverIsSequence : Bool
  receiverIsArray : Bool
  isSequenceStdlibFunction : Bool
  deriving DecidableEq, Repr

def decodeOperation : UInt8 → Option Operation
  | 0 => some .flatMap
  | 1 => some .flatMapIndexed
  | _ => none

def decodeCallbackForm : UInt8 → Option CallbackForm
  | 0 => some .packedFunctionValue
  | 1 => some .expandedCalleeEnvironment
  | _ => none

def action (input : Input) : Action :=
  if !input.isSequenceStdlibFunction || !input.receiverIsSequence || input.receiverIsArray then
    .preserve
  else
    match decodeOperation input.operation, decodeCallbackForm input.callbackForm with
    | some .flatMap, some .packedFunctionValue => .unpackPackedFunctionValue
    | some .flatMap, some .expandedCalleeEnvironment => .useExpandedCalleeEnvironment
    | some .flatMapIndexed, some .packedFunctionValue => .unpackPackedFunctionValue
    | some .flatMapIndexed, some .expandedCalleeEnvironment => .useExpandedCalleeEnvironment
    | _, _ => .preserve

def propagatesSequenceResult (input : Input) : Bool :=
  action input != .preserve

def packedFlatMapInput : Input := {
  operation := 0
  callbackForm := 0
  receiverIsSequence := true
  receiverIsArray := false
  isSequenceStdlibFunction := true
}

def expandedIndexedFlatMapInput : Input := {
  operation := 1
  callbackForm := 1
  receiverIsSequence := true
  receiverIsArray := false
  isSequenceStdlibFunction := true
}

theorem flat_map_unpacks_packed_function_value :
    action packedFlatMapInput = .unpackPackedFunctionValue := by
  rfl

theorem indexed_flat_map_uses_expanded_callee_environment :
    action expandedIndexedFlatMapInput = .useExpandedCalleeEnvironment := by
  rfl

theorem source_backed_shadow_is_preserved (input : Input)
    (h : input.isSequenceStdlibFunction = false) : action input = .preserve := by
  simp [action, h]

theorem arrays_are_not_sequence_flat_map_receivers (input : Input)
    (h : input.receiverIsArray = true) : action input = .preserve := by
  simp [action, h]

theorem sequence_result_propagates_only_after_rewrite (input : Input) :
    propagatesSequenceResult input = (action input != .preserve) := by
  rfl

end ParserProofs.SequenceFlatMapPlan
