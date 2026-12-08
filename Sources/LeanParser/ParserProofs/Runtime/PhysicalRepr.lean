/-
Record-shaped physical representation decision for the generated scalar binding.
-/
import ParserProofs.PhysicalTypeLowering

namespace ParserProofs.Runtime.PhysicalRepr

structure ReprInput where
  isStringStruct : UInt8

structure ReprResult where
  repr : UInt8

-- @describe scalar
def run (input : ReprInput) : ReprResult :=
  match ParserProofs.physicalRepr (input.isStringStruct != 0) with
  | .int64Scalar => ⟨0⟩
  | .stringStructAggregate => ⟨1⟩

end ParserProofs.Runtime.PhysicalRepr
