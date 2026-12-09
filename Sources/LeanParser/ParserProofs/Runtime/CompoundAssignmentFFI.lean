import ParserProofs.CompoundAssignment
import ParserProofs.Runtime.TypeArgumentScans

namespace ParserProofs.Runtime.CompoundAssignmentFFI

open ParserProofs.CompoundAssignment
open TypeArguments.FFI

private def encodeOperator : Operator → UInt64
  | .plus => 1
  | .minus => 2
  | .times => 3
  | .div => 4
  | .mod => 5

@[export kswiftk_lean_compound_assignment_scan]
def scanFFI (context count : USize) : IO UInt64 :=
  let input := callbackInput context count
  pure <| match scan input 0 {} input.count with
  | none => 0
  | some (index, op) => index.toUInt64 * 8 + encodeOperator op

private def decodeLHS : UInt8 → LHS
  | 0 => .name
  | 1 => .indexed
  | 2 => .member
  | 3 => .safeMember
  | 4 => .call
  | 5 => .thisRef
  | 6 => .nullAssert
  | _ => .other

private def encodePlan : Plan → UInt8
  | .reject => 0
  | .name => 1
  | .indexed => 2
  | .member => 3
  | .safeMember => 4
  | .callResult => 5
  | .nullAssertedIndexed => 6

@[export kswiftk_lean_compound_assignment_plan]
def planFFI (lhs allowMemberAssign explicitCall hasTypeArguments hasArguments
    hasIndexedOperand : UInt8) : UInt8 :=
  encodePlan <| plan (decodeLHS lhs) (allowMemberAssign != 0) (explicitCall != 0)
    (hasTypeArguments != 0) (hasArguments != 0) (hasIndexedOperand != 0)

end ParserProofs.Runtime.CompoundAssignmentFFI
