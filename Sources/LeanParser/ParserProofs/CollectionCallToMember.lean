set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.CollectionCallPropagation

inductive Operation where
  | groupBy
  | associateBy
  | associateWith
  | associate
  | associateByTo
  | associateWithTo
  | groupByTo
  | map
  | filter
  | mapValues
  | mapKeys
  | filterKeys
  | filterValues
  | toList
  | take
  | drop
  | reversed
  | asReversed
  | sorted
  | distinct
  | shuffled
  | scan
  | runningFold
  | mapIndexed
  | mapNotNull
  | filterIndexed
  | filterNot
  | chunked
  | windowed
  | unknown

def Operation.ofCode : UInt8 → Operation
  | 1 => .groupBy
  | 2 => .associateBy
  | 3 => .associateWith
  | 4 => .associate
  | 5 => .associateByTo
  | 6 => .associateWithTo
  | 7 => .groupByTo
  | 8 => .map
  | 9 => .filter
  | 10 => .mapValues
  | 11 => .mapKeys
  | 12 => .filterKeys
  | 13 => .filterValues
  | 14 => .toList
  | 15 => .take
  | 16 => .drop
  | 17 => .reversed
  | 18 => .asReversed
  | 19 => .sorted
  | 20 => .distinct
  | 21 => .shuffled
  | 22 => .scan
  | 23 => .runningFold
  | 24 => .mapIndexed
  | 25 => .mapNotNull
  | 26 => .filterIndexed
  | 27 => .filterNot
  | 28 => .chunked
  | 29 => .windowed
  | _ => .unknown

structure Result where
  addList : Bool := false
  addMap : Bool := false
  deriving DecidableEq

def listOrMapResult (operation : Operation) (listReceiver mapReceiver : Bool) : Result :=
  match operation with
  | .groupBy | .associateBy | .associateWith | .associate | .associateByTo
  | .associateWithTo | .groupByTo => { addMap := listReceiver }
  | .map | .toList => { addList := mapReceiver }
  | .filter | .mapValues | .mapKeys | .filterKeys | .filterValues => { addMap := mapReceiver }
  | .take | .drop | .reversed | .asReversed | .sorted | .distinct | .shuffled
  | .scan | .runningFold => { addList := listReceiver }
  | _ => {}

def rangeAddsList : Operation → Bool
  | .toList | .map | .mapIndexed | .mapNotNull | .filter | .filterIndexed
  | .filterNot | .chunked | .windowed | .take | .drop | .sorted => true
  | _ => false

def propagate (operation : Operation) (listReceiver mapReceiver rangeReceiver : Bool) : Result :=
  let result := listOrMapResult operation listReceiver mapReceiver
  { result with addList := result.addList || (rangeReceiver && rangeAddsList operation) }

theorem noReceiverFacts (operation : Operation) :
    propagate operation false false false = {} := by
  cases operation <;> rfl

theorem unknownOperation (listReceiver mapReceiver rangeReceiver : Bool) :
    propagate .unknown listReceiver mapReceiver rangeReceiver = {} := by
  cases rangeReceiver <;> rfl

theorem rangeDoesNotAffectMap (operation : Operation) (listReceiver mapReceiver rangeReceiver : Bool) :
    (propagate operation listReceiver mapReceiver rangeReceiver).addMap =
      (listOrMapResult operation listReceiver mapReceiver).addMap := rfl

theorem filterKeepsMapAndAddsListFromRange (listReceiver : Bool) :
    propagate .filter listReceiver true true = { addList := true, addMap := true } := rfl

end ParserProofs.CollectionCallPropagation
end

section
namespace ParserProofs.CollectionHOFRewritePlan

def operationZip : UInt8 := 1
def operationZipWithNext : UInt8 := 2

def rewriteNone : UInt8 := 0
def rewriteZip : UInt8 := 1
def rewriteZipTransform : UInt8 := 2
def rewriteZipWithNext : UInt8 := 4
def rewriteZipWithNextTransform : UInt8 := 5

def noArgument : UInt8 := 255

structure Input where
  operation : UInt8
  argumentCount : UInt8
  receiverIsTrackedList : UInt8
  otherIsGenericKotlinArray : UInt8
  hasResult : UInt8
  canThrow : UInt8
  hasThrownResult : UInt8
  deriving Repr, DecidableEq

structure Result where
  rewriteCode : UInt8
  otherArgumentIndex : UInt8
  transformArgumentIndex : UInt8
  environmentArgumentIndex : UInt8
  bridgeCanThrow : UInt8
  forwardThrownResult : UInt8
  resultActions : UInt8
  deriving Repr, DecidableEq

def rewriteCode (input : Input) : UInt8 :=
  if input.receiverIsTrackedList == 0 then rewriteNone else
  match input.operation.toNat, input.argumentCount.toNat with
  | 1, 2 => if input.otherIsGenericKotlinArray == 0 then rewriteZip else rewriteNone
  | 1, 3 => if input.otherIsGenericKotlinArray == 0 then rewriteZipTransform else rewriteNone
  | 1, 4 => if input.otherIsGenericKotlinArray == 0 then rewriteZipTransform else rewriteNone
  | 2, 1 => rewriteZipWithNext
  | 2, 2 => rewriteZipWithNextTransform
  | 2, 3 => rewriteZipWithNextTransform
  | _, _ => rewriteNone

def isTransformRewrite (code : UInt8) : Bool :=
  code == rewriteZipTransform || code == rewriteZipWithNextTransform

def tracksListResult (code : UInt8) : Bool :=
  code == rewriteZip || code == rewriteZipTransform ||
    code == rewriteZipWithNext || code == rewriteZipWithNextTransform

def run (input : Input) : Result :=
  let code := rewriteCode input
  let zipTransform := code == rewriteZipTransform
  let nextTransform := code == rewriteZipWithNextTransform
  let hasSuppliedEnvironment := (zipTransform && input.argumentCount == 4) ||
    (nextTransform && input.argumentCount == 3)
  let synthesizeEnvironment := (zipTransform && input.argumentCount == 3) ||
    (nextTransform && input.argumentCount == 2)
  let resultActions :=
    (if synthesizeEnvironment then 1 else 0) +
    (if input.hasResult != 0 && tracksListResult code then 2 else 0) +
    (if input.hasResult != 0 && code != rewriteNone then 4 else 0)
  {
    rewriteCode := code
    otherArgumentIndex := if code == rewriteZip || zipTransform then 1 else noArgument
    transformArgumentIndex :=
      if zipTransform then 2 else if nextTransform then 1 else noArgument
    environmentArgumentIndex :=
      if hasSuppliedEnvironment then
        if zipTransform then 3 else 2
      else noArgument
    bridgeCanThrow := if isTransformRewrite code && input.canThrow != 0 then 1 else 0
    forwardThrownResult := if isTransformRewrite code && input.hasThrownResult != 0 then 1 else 0
    resultActions := resultActions
  }

theorem zip_list_receiver_uses_list_bridge :
    (run ⟨operationZip, 2, 1, 0, 1, 0, 0⟩).rewriteCode = rewriteZip := by
  rfl

theorem zip_array_argument_keeps_generic_call :
    (run ⟨operationZip, 2, 1, 1, 1, 0, 0⟩).rewriteCode = rewriteNone := by
  rfl

theorem zip_untracked_receiver_keeps_generic_call :
    (run ⟨operationZip, 2, 0, 0, 1, 0, 0⟩).rewriteCode = rewriteNone := by
  rfl

theorem zip_transform_adds_missing_environment_and_preserves_throw_channel :
    let result := run ⟨operationZip, 3, 1, 0, 1, 1, 1⟩
    result.rewriteCode = rewriteZipTransform ∧
      result.transformArgumentIndex = 2 ∧
      result.environmentArgumentIndex = noArgument ∧
      result.bridgeCanThrow = 1 ∧
      result.forwardThrownResult = 1 ∧
      result.resultActions = 7 := by
  decide

theorem zip_transform_uses_supplied_environment :
    let result := run ⟨operationZip, 4, 1, 0, 0, 1, 1⟩
    result.environmentArgumentIndex = 3 ∧ result.resultActions = 0 := by
  decide

theorem retired_operation_code_keeps_original_call :
    run ⟨3, 1, 1, 0, 1, 1, 1⟩ =
      ⟨rewriteNone, noArgument, noArgument, noArgument, 0, 0, 0⟩ := by
  decide

theorem zip_with_next_transform_tracks_and_forwards_exceptions :
    let result := run ⟨operationZipWithNext, 2, 1, 0, 1, 1, 1⟩
    result.rewriteCode = rewriteZipWithNextTransform ∧
      result.transformArgumentIndex = 1 ∧
      result.forwardThrownResult = 1 ∧
      result.resultActions = 7 := by
  decide

end ParserProofs.CollectionHOFRewritePlan
end

section
namespace ParserProofs.CollectionMemberRewrite

structure Input where
  operation : Nat
  argumentCount : Nat
  list : Bool
  map : Bool
  set : Bool
  array : Bool
  range : Bool
  ulongRange : Bool
  deriving DecidableEq

structure Plan where
  target : Nat
  preserveThrownResult : Bool
  deriving DecidableEq

def sourceFallback : Nat := 0
def listSize : Nat := 1
def mapSize : Nat := 2
def setSize : Nat := 3
def arraySize : Nat := 4
def rangeCount : Nat := 5
def listIsEmpty : Nat := 6
def setIsEmpty : Nat := 7
def mapIsEmpty : Nat := 8
def rangeIsEmpty : Nat := 9
def sizeOperation : Nat := 0
def countOperation : Nat := 1
def isEmptyOperation : Nat := 2

def selectSize (input : Input) : Nat :=
  if input.list then listSize
  else if input.map then mapSize
  else if input.set then setSize
  else if input.array then arraySize
  else if input.range && !input.ulongRange then rangeCount
  else sourceFallback

def selectIsEmpty (input : Input) : Nat :=
  if input.list then listIsEmpty
  else if input.set then setIsEmpty
  else if input.map then mapIsEmpty
  else if input.range && !input.ulongRange then rangeIsEmpty
  else sourceFallback

def select (input : Input) : Nat :=
  if input.argumentCount != 1 then sourceFallback
  else if input.operation == sizeOperation || input.operation == countOperation then selectSize input
  else if input.operation == isEmptyOperation then selectIsEmpty input
  else sourceFallback

def run (input : Input) : Plan :=
  let target := select input
  { target := target, preserveThrownResult := target == listSize || target == listIsEmpty }

theorem size_prefers_list_over_all_other_tracked_facts :
    run { operation := 0, argumentCount := 1, list := true, map := true, set := true,
          array := true, range := true, ulongRange := true } =
      { target := listSize, preserveThrownResult := true } := by
  rfl

theorem size_prefers_map_over_set_array_and_range :
    run { operation := 1, argumentCount := 1, list := false, map := true, set := true,
          array := true, range := true, ulongRange := false } =
      { target := mapSize, preserveThrownResult := false } := by
  rfl

theorem size_prefers_set_over_array_and_range :
    run { operation := 0, argumentCount := 1, list := false, map := false, set := true,
          array := true, range := true, ulongRange := false } =
      { target := setSize, preserveThrownResult := false } := by
  rfl

theorem size_prefers_array_over_range :
    run { operation := 0, argumentCount := 1, list := false, map := false, set := false,
          array := true, range := true, ulongRange := false } =
      { target := arraySize, preserveThrownResult := false } := by
  rfl

theorem unsigned_range_size_uses_source_fallback :
    run { operation := 1, argumentCount := 1, list := false, map := false, set := false,
          array := false, range := true, ulongRange := true } =
      { target := sourceFallback, preserveThrownResult := false } := by
  rfl

theorem is_empty_prefers_list_over_all_other_tracked_facts :
    run { operation := 2, argumentCount := 1, list := true, map := true, set := true,
          array := true, range := true, ulongRange := true } =
      { target := listIsEmpty, preserveThrownResult := true } := by
  rfl

theorem is_empty_prefers_set_over_map_and_range :
    run { operation := 2, argumentCount := 1, list := false, map := true, set := true,
          array := false, range := true, ulongRange := false } =
      { target := setIsEmpty, preserveThrownResult := false } := by
  rfl

theorem is_empty_prefers_map_over_range :
    run { operation := 2, argumentCount := 1, list := false, map := true, set := false,
          array := false, range := true, ulongRange := false } =
      { target := mapIsEmpty, preserveThrownResult := false } := by
  rfl

theorem unsigned_range_is_empty_uses_source_fallback :
    run { operation := 2, argumentCount := 1, list := false, map := false, set := false,
          array := false, range := true, ulongRange := true } =
      { target := sourceFallback, preserveThrownResult := false } := by
  rfl

theorem wrong_arity_uses_source_fallback :
    run { operation := 2, argumentCount := 2, list := true, map := false, set := false,
          array := false, range := false, ulongRange := false } =
      { target := sourceFallback, preserveThrownResult := false } := by
  rfl

end ParserProofs.CollectionMemberRewrite
end

section

/- Destination collection rewrite planning. -/

namespace ParserProofs.ToCollectionRewrite

inductive Runtime where
  | none
  | collection
  | sequence
  deriving DecidableEq, Repr

inductive ResultKind where
  | untracked
  | list
  | set
  deriving DecidableEq, Repr

structure ReceiverFacts where
  isList : Bool
  isSet : Bool
  isArray : Bool
  isSequence : Bool
  deriving DecidableEq, Repr

structure DestinationFacts where
  isList : Bool
  isSet : Bool
  deriving DecidableEq, Repr

structure Plan where
  runtime : Runtime
  aliasesDestination : Bool
  resultKind : ResultKind
  deriving DecidableEq, Repr

def plan (receiver : ReceiverFacts) (destination : DestinationFacts) : Plan :=
  let runtime :=
    if receiver.isList || receiver.isSet || receiver.isArray then
      Runtime.collection
    else if receiver.isSequence then
      Runtime.sequence
    else
      Runtime.none
  let aliasesDestination := match runtime with
    | .none => false
    | _ => true
  let resultKind :=
    if !aliasesDestination then
      ResultKind.untracked
    else if destination.isList then
      ResultKind.list
    else if destination.isSet then
      ResultKind.set
    else
      ResultKind.untracked
  { runtime := runtime, aliasesDestination := aliasesDestination, resultKind := resultKind }

end ParserProofs.ToCollectionRewrite

end
