import ParserProofs.BuiltinCompoundAssignment

namespace ParserProofs.Runtime.BuiltinCompoundAssignment

open ParserProofs.BuiltinCompoundAssignment

structure Input where
  operation : UInt8
  lhs : UInt8
  rhs : UInt8
  rhsApproximated : UInt8

structure Result where
  availability : UInt8
  invalidCharArithmetic : UInt8

private def decodeOperation : UInt8 → Operation
  | 0 => .add
  | 1 => .subtract
  | 2 => .otherArithmetic
  | _ => .nonArithmetic

private def decodeOperand : UInt8 → Operand
  | 1 => .int
  | 2 => .otherNumeric
  | 3 => .unsignedNumeric
  | 4 => .char
  | 5 => .nullableChar
  | 6 => .string
  | 7 => .nullableString
  | 8 => .normalizedString
  | 9 => .nothing
  | _ => .other

private def encodeAvailability : Availability → UInt8
  | .unavailable => 0
  | .allowed => 1
  | .invalidChar => 2

-- @describe scalar
def run (input : Input) : Result :=
  let op := decodeOperation input.operation
  let lhs := decodeOperand input.lhs
  let rhs := decodeOperand input.rhs
  ⟨encodeAvailability (availability op lhs rhs (input.rhsApproximated != 0)),
    if invalidCharArithmetic op lhs rhs then 1 else 0⟩

end ParserProofs.Runtime.BuiltinCompoundAssignment
