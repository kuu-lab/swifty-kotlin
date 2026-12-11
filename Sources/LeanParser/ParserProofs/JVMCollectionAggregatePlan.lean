import ParserProofs.JVMAggregateNumeric

set_option warningAsError true

namespace ParserProofs.JVMCollectionAggregatePlan

open ParserProofs.JVMAggregateNumeric

inductive Operation where
  | unknown | sum | average | runningReduce
  deriving DecidableEq, Repr

/-- Owners are the exact JVM reference owners used by the production builder.
    Range owners are distinct because only average is an intrinsic there. -/
inductive Owner where
  | unavailable | iterable | collection | list | set | arrayList
  | intRange | intProgression | other
  deriving DecidableEq, Repr

inductive Projection where
  | unavailable | invariant | out | input | star
  deriving DecidableEq, Repr

inductive Nullability where
  | unknown | nonNull | nullable | platform
  deriving DecidableEq, Repr

inductive CallbackShape where
  | unavailable | binary | otherArity | notFunction
  deriving DecidableEq, Repr

inductive Selection where
  | none | runningReduce | numericAggregate
  deriving DecidableEq, Repr

inductive Rejection where
  | none | unsupportedOperation | invalidArgumentCount | spreadArgument
  | unsupportedOwner | extensionCall | missingElementType | rejectedProjection
  | nullableElement | nonPrimitiveElement | unsupportedElementType
  deriving DecidableEq, Repr

structure Input where
  operation : Operation
  typeOwner : Owner
  expressionOwner : Owner
  argumentCount : Nat
  firstArgumentIsSpread : Bool
  isExtension : Bool
  projection : Projection
  elementType : Option Element
  elementNullability : Nullability
  primitiveNullability : Nullability
  callbackShape : CallbackShape
  deriving DecidableEq, Repr

structure Plan where
  selection : Selection
  elementType : Option Element
  accumulatorType : Option NumericType
  usesCounter : Bool
  emptyAverageIsNaN : Bool
  rejection : Rejection
  callbackRejected : Bool
  deriving DecidableEq, Repr

def reject (reason : Rejection) : Plan := {
  selection := .none
  elementType := none
  accumulatorType := none
  usesCounter := false
  emptyAverageIsNaN := false
  rejection := reason
  callbackRejected := false
}

def isIterableOwner : Owner → Bool
  | .iterable | .collection | .list | .set | .arrayList => true
  | .unavailable | .intRange | .intProgression | .other => false

def isIntRangeOwner : Owner → Bool
  | .intRange | .intProgression => true
  | .unavailable | .iterable | .collection | .list | .set | .arrayList | .other => false

def acceptsNumericOwner (operation : Operation) (owner : Owner) : Bool :=
  isIterableOwner owner || (operation == .average && isIntRangeOwner owner)

def numericSelection (element : Element) (numeric : NumericPlan) : Plan := {
  selection := .numericAggregate
  elementType := some element
  accumulatorType := some numeric.accumulatorType
  usesCounter := numeric.usesCounter
  emptyAverageIsNaN := numeric.emptyAverageIsNaN
  rejection := .none
  callbackRejected := false
}

def runningReducePlan (input : Input) : Plan :=
  if input.argumentCount != 1 then
    reject .invalidArgumentCount
  else if input.firstArgumentIsSpread then
    reject .spreadArgument
  else if !isIterableOwner input.typeOwner then
    reject .unsupportedOwner
  else if input.isExtension then
    reject .extensionCall
  else {
    selection := .runningReduce
    elementType := none
    accumulatorType := none
    usesCounter := false
    emptyAverageIsNaN := false
    rejection := .none
    callbackRejected := input.callbackShape != .binary
  }

def projectedNumericPlan (operation : Operation) (input : Input) : Plan :=
  match input.projection with
  | .unavailable => reject .missingElementType
  | .input | .star => reject .rejectedProjection
  | .invariant | .out =>
    if input.elementNullability != .nonNull then
      reject .nullableElement
    else match input.elementType with
    | none => reject .nonPrimitiveElement
    | some element =>
      if input.primitiveNullability != .nonNull then
        reject .nullableElement
      else match numericPlan (operation == .average) element with
      | none => reject .unsupportedElementType
      | some numeric => numericSelection element numeric

def numericAggregatePlan (operation : Operation) (input : Input) : Plan :=
  if input.argumentCount != 0 then
    reject .invalidArgumentCount
  else if !acceptsNumericOwner operation input.expressionOwner then
    reject .unsupportedOwner
  else if isIntRangeOwner input.expressionOwner then
    -- The owner gate above has already restricted this branch to average.
    match numericPlan true .int with
    | none => reject .unsupportedElementType
    | some numeric => numericSelection .int numeric
  else
    projectedNumericPlan operation input

def plan (input : Input) : Plan :=
  match input.operation with
  | .unknown => reject .unsupportedOperation
  | .runningReduce => runningReducePlan input
  | .sum | .average => numericAggregatePlan input.operation input

def validNumericInput : Input := {
  operation := .sum
  typeOwner := .unavailable
  expressionOwner := .iterable
  argumentCount := 0
  firstArgumentIsSpread := false
  isExtension := false
  projection := .invariant
  elementType := some .int
  elementNullability := .nonNull
  primitiveNullability := .nonNull
  callbackShape := .unavailable
}

def validRunningReduceInput : Input := {
  validNumericInput with
    operation := .runningReduce
    typeOwner := .iterable
    expressionOwner := .unavailable
    argumentCount := 1
    callbackShape := .binary
}

theorem iterable_int_sum_selects_int_accumulator :
    (plan validNumericInput).selection = .numericAggregate ∧
    (plan validNumericInput).elementType = some .int ∧
    (plan validNumericInput).accumulatorType = some .int ∧
    (plan validNumericInput).usesCounter = false := by
  native_decide

theorem collection_short_sum_widens_to_int :
    (plan { validNumericInput with expressionOwner := .collection, elementType := some .short }).accumulatorType =
      some .int := by
  native_decide

theorem collection_ubyte_sum_accumulates_in_uint :
    (plan { validNumericInput with elementType := some .ubyte }).accumulatorType = some .uint ∧
    (plan { validNumericInput with elementType := some .ushort }).accumulatorType = some .uint := by
  native_decide

theorem average_uses_double_counter_and_empty_nan :
    let averageInput := { validNumericInput with operation := .average, elementType := some .long }
    (plan averageInput).accumulatorType = some .double ∧
    (plan averageInput).usesCounter = true ∧
    (plan averageInput).emptyAverageIsNaN = true := by
  native_decide

theorem int_range_average_uses_int_elements :
    let rangeInput := { validNumericInput with
      operation := .average
      expressionOwner := .intRange
      projection := .unavailable
      elementType := none
    }
    (plan rangeInput).selection = .numericAggregate ∧
    (plan rangeInput).elementType = some .int ∧
    (plan rangeInput).accumulatorType = some .double := by
  native_decide

theorem int_range_sum_is_not_this_intrinsic :
    (plan { validNumericInput with expressionOwner := .intRange }).rejection = .unsupportedOwner := by
  native_decide

theorem projections_and_element_types_reject_in_production_order :
    (plan { validNumericInput with projection := .input }).rejection = .rejectedProjection ∧
    (plan { validNumericInput with projection := .star }).rejection = .rejectedProjection ∧
    (plan { validNumericInput with elementNullability := .nullable }).rejection = .nullableElement ∧
    (plan { validNumericInput with elementType := none }).rejection = .nonPrimitiveElement ∧
    (plan { validNumericInput with elementType := some .char }).rejection = .unsupportedElementType := by
  native_decide

theorem running_reduce_selection_and_callback_shape :
    (plan validRunningReduceInput).selection = .runningReduce ∧
    (plan validRunningReduceInput).callbackRejected = false ∧
    (plan { validRunningReduceInput with callbackShape := .otherArity }).callbackRejected = true ∧
    (plan { validRunningReduceInput with callbackShape := .notFunction }).callbackRejected = true := by
  native_decide

theorem running_reduce_rejections :
    (plan { validRunningReduceInput with argumentCount := 0 }).rejection = .invalidArgumentCount ∧
    (plan { validRunningReduceInput with firstArgumentIsSpread := true }).rejection = .spreadArgument ∧
    (plan { validRunningReduceInput with typeOwner := .intRange }).rejection = .unsupportedOwner ∧
    (plan { validRunningReduceInput with isExtension := true }).rejection = .extensionCall := by
  native_decide

end ParserProofs.JVMCollectionAggregatePlan
