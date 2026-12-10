set_option warningAsError true

namespace ParserProofs.JVMAggregateNumeric

/-- Numeric primitive elements visible to JVM collection aggregate planning.
    The runtime bridge assigns stable tags to these constructors. -/
inductive Element where
  | byte | short | int | long | float | double
  | ubyte | ushort | uint | ulong
  | char | boolean
  deriving DecidableEq, Repr

/-- JVM accumulator/result types used by numeric aggregate plans. -/
inductive NumericType where
  | int | long | float | double | uint | ulong
  deriving DecidableEq, Repr

def NumericType.width : NumericType → Nat
  | .long | .double | .ulong => 2
  | .int | .float | .uint => 1

structure NumericPlan where
  resultType : NumericType
  accumulatorType : NumericType
  usesCounter : Bool
  emptyAverageIsNaN : Bool
  deriving DecidableEq, Repr

/-- Kotlin's Iterable sum widens Byte and Short to Int, keeps the wide or
    floating signed types, and accumulates small unsigned types in UInt. -/
def sumAccumulatorType : Element → Option NumericType
  | .byte | .short | .int => some .int
  | .long => some .long
  | .float => some .float
  | .double => some .double
  | .ubyte | .ushort | .uint => some .uint
  | .ulong => some .ulong
  | .char | .boolean => none

def averageSupported : Element → Bool
  | .byte | .short | .int | .long | .float | .double => true
  | .ubyte | .ushort | .uint | .ulong | .char | .boolean => false

/-- Numeric shape shared by sum and average. Average always accumulates in
    Double and uses an element counter so an empty input produces NaN. -/
def numericPlan (isAverage : Bool) (element : Element) : Option NumericPlan :=
  if isAverage then
    if averageSupported element then
      some {
        resultType := .double
        accumulatorType := .double
        usesCounter := true
        emptyAverageIsNaN := true
      }
    else none
  else
    match sumAccumulatorType element with
    | none => none
    | some type =>
      some {
        resultType := type
        accumulatorType := type
        usesCounter := false
        emptyAverageIsNaN := false
      }

theorem byte_sum_widens_to_int :
    numericPlan false .byte =
      some ⟨.int, .int, false, false⟩ := rfl

theorem short_sum_widens_to_int :
    numericPlan false .short =
      some ⟨.int, .int, false, false⟩ := rfl

theorem uint_sum_stays_uint :
    numericPlan false .uint =
      some ⟨.uint, .uint, false, false⟩ := rfl

theorem ulong_sum_stays_ulong :
    numericPlan false .ulong =
      some ⟨.ulong, .ulong, false, false⟩ := rfl

theorem char_and_boolean_are_not_sum_elements :
    numericPlan false .char = none ∧ numericPlan false .boolean = none := by
  native_decide

theorem unsigned_types_are_not_average_elements :
    numericPlan true .ubyte = none ∧ numericPlan true .ushort = none ∧
    numericPlan true .uint = none ∧ numericPlan true .ulong = none := by
  native_decide

theorem average_plan_shape (element : Element) (plan : NumericPlan) :
    numericPlan true element = some plan →
    plan.resultType = .double ∧ plan.accumulatorType = .double ∧
      plan.usesCounter = true ∧ plan.emptyAverageIsNaN = true := by
  rcases plan with ⟨resultType, accumulatorType, usesCounter, emptyAverageIsNaN⟩
  cases element <;> cases resultType <;> cases accumulatorType <;>
    cases usesCounter <;> cases emptyAverageIsNaN <;> decide

theorem sum_result_is_accumulator (element : Element) (plan : NumericPlan) :
    numericPlan false element = some plan →
    plan.resultType = plan.accumulatorType := by
  rcases plan with ⟨resultType, accumulatorType, usesCounter, emptyAverageIsNaN⟩
  cases element <;> cases resultType <;> cases accumulatorType <;>
    cases usesCounter <;> cases emptyAverageIsNaN <;> decide

theorem average_double_is_category_two (element : Element) (plan : NumericPlan) :
    numericPlan true element = some plan →
    plan.accumulatorType.width = 2 := by
  intro selected
  have shape := average_plan_shape element plan selected
  exact shape.2.1 ▸ by decide

end ParserProofs.JVMAggregateNumeric
