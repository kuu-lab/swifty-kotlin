/-
Record-shaped implicit-member probe classification for the generated word
binding. Numeric tags are decoded into the proof module's typed shape before
the acquisition policy runs, so unknown tags degrade to the same no-probe
shape rather than selecting a type accidentally.
-/
import ParserProofs.ImplicitMemberProbe

namespace ParserProofs.Runtime.ImplicitMemberProbe

open ParserProofs.ImplicitMemberProbe

structure Input where
  expressionKind : UInt64
  binaryOperator : UInt64
  unaryOperator : UInt64
  unaryOperandKind : UInt64

structure Result where
  acquisitionMethod : UInt64

-- @describe word
def run (input : Input) : Result :=
  let shape : ArgumentShape := {
    expressionKind := expressionKindFromUInt64 input.expressionKind
    binaryOperator := binaryOperatorFromUInt64 input.binaryOperator
    unaryOperator := unaryOperatorFromUInt64 input.unaryOperator
    unaryOperandKind := expressionKindFromUInt64 input.unaryOperandKind
  }
  { acquisitionMethod := acquisitionMethodToUInt64 (ParserProofs.ImplicitMemberProbe.acquisitionMethod shape) }

end ParserProofs.Runtime.ImplicitMemberProbe
