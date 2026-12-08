/-
Record-shaped null assertion decision for the generated scalar binding.
-/
import ParserProofs.NullAssertPlan

namespace ParserProofs.Runtime.NullAssertPlan

structure NullAssertScalarInput where
  probeCannotBeNull : UInt8
  hasMessage : UInt8
  hasPrimitiveUnbox : UInt8
  hasValueClassUnbox : UInt8

structure NullAssertScalarResult where
  probeRoute : UInt8
  resultRoute : UInt8

private def boolOf (tag : UInt8) : Bool := tag != 0

-- @describe scalar
def run (input : NullAssertScalarInput) : NullAssertScalarResult :=
  let semantic : ParserProofs.NullAssertInput := {
    probeCannotBeNull := boolOf input.probeCannotBeNull
    hasMessage := boolOf input.hasMessage
    hasPrimitiveUnbox := boolOf input.hasPrimitiveUnbox
    hasValueClassUnbox := boolOf input.hasValueClassUnbox
  }
  let probe : UInt8 := match ParserProofs.probeRoute semantic with
    | .skipProbe => 0
    | .notnull => 1
    | .notnullMsg => 2
  let result : UInt8 := match ParserProofs.resultRoute semantic with
    | .copyOperand => 0
    | .primitiveUnbox => 1
    | .valueClassUnbox => 2
  { probeRoute := probe, resultRoute := result }

end ParserProofs.Runtime.NullAssertPlan
