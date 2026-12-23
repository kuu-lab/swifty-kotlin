import ParserProofs.CompoundAssignmentPlanning

namespace ParserProofs.Runtime.BuiltinCompoundAssignment

open ParserProofs.BuiltinCompoundAssignment

structure Input where
  operation : Operation
  lhs : Operand
  rhs : Operand
  rhsApproximated : Bool

structure Result where
  availability : Availability
  invalidCharArithmetic : Bool

-- @describe scalar
def run (input : Input) : Result :=
  ⟨availability input.operation input.lhs input.rhs input.rhsApproximated,
    invalidCharArithmetic input.operation input.lhs input.rhs⟩

end ParserProofs.Runtime.BuiltinCompoundAssignment
