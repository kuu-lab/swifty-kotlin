import ParserProofs.PhysicalTypeLowering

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
-- @describe scalar
def run (input : Input) : Result :=
  let result := physicalRepr (input.resultAggregate != 0)
  ⟨conversion (physicalRepr (input.lhsAggregate != 0)) result,
   conversion (physicalRepr (input.rhsAggregate != 0)) result,
   UInt8.ofNat (encodeRepr result).toNat⟩

end ParserProofs.Runtime.NativeElvis
