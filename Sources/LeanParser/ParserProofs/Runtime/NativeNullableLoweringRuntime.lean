import BackendProofs.PhysicalValueClassPlans

namespace ParserProofs.Runtime.NativeElvis

structure Input where
  lhsAggregate : UInt8
  rhsAggregate : UInt8
  resultAggregate : UInt8

structure Result where
  lhsConversion : UInt8
  rhsConversion : UInt8
  selectAggregate : UInt8
  deriving DecidableEq

private def conversion : PhysicalRepr → PhysicalRepr → UInt8
  | .int64Scalar, .stringStructAggregate => 1
  | .stringStructAggregate, .int64Scalar => 2
  | _, _ => 0

/-- The normalized operands and the null check use the select's physical representation. -/
-- @describe scalar ParserProofs.Runtime.NativeElvis.run
def run (input : Input) : Result :=
  let result := physicalRepr (input.resultAggregate != 0)
  ⟨conversion (physicalRepr (input.lhsAggregate != 0)) result,
   conversion (physicalRepr (input.rhsAggregate != 0)) result,
   UInt8.ofNat (encodeRepr result).toNat⟩

end ParserProofs.Runtime.NativeElvis

namespace ParserProofs.Runtime.NativeNullableZero

inductive Shape where
  | primitive
  | nullablePrimitive
  | platformPrimitive
  | nominal
  | unit
  | nullableUnit
  | platformUnit
  | other

structure Input where
  shape : Shape
  isEnum : Bool
  isCharset : Bool

structure Result where
  preservesZero : Bool

/-- A jump-if-non-null compares only against the sentinel for raw scalar
    representations. Zero is additionally null for reference-like values. -/
-- @describe scalar ParserProofs.Runtime.NativeNullableZero.run
def run (input : Input) : Result :=
  ⟨match input.shape with
   | .nullablePrimitive | .platformPrimitive | .unit | .nullableUnit | .platformUnit => true
   | .nominal => input.isEnum || input.isCharset
   | .primitive | .other => false⟩

theorem nominalZero (isEnum isCharset : Bool) :
    (run ⟨.nominal, isEnum, isCharset⟩).preservesZero = (isEnum || isCharset) := rfl

theorem referenceNull (isEnum isCharset : Bool) :
    (run ⟨.other, isEnum, isCharset⟩).preservesZero = false := rfl

end ParserProofs.Runtime.NativeNullableZero
