/-
Record-shaped nullable floating equality decision for the generated scalar binding.
-/
import ParserProofs.JVMNullableFloatingEquality

namespace ParserProofs.Runtime.JVMNullableFloatingEquality

open ParserProofs.JVMNullableFloatingEquality

structure Input where
  operatorCode : UInt8
  leftShape : UInt8
  rightShape : UInt8

structure Result where
  route : UInt8
  floatingTag : UInt8
  inverted : UInt8

private def decodeOperator : UInt8 → Option EqualityOperator
  | 6 => some .equal
  | 7 => some .notEqual
  | _ => some .nonEquality

private def decodeShape : UInt8 → Option OperandShape
  | 0 => some .primitiveFloat
  | 1 => some .primitiveDouble
  | 2 => some .floatWrapper
  | 3 => some .doubleWrapper
  | 4 => some .otherPrimitive
  | 5 => some .otherReference
  | _ => none

private def routeCode : EqualityRoute → UInt8
  | .fallback => 0
  | .nullableIEEE => 1

private def kindCode : Option FloatingKind → UInt8
  | some .float => 0
  | some .double => 1
  | none => 255

-- @describe scalar
def run (input : Input) : Result :=
  match decodeOperator input.operatorCode, decodeShape input.leftShape, decodeShape input.rightShape with
  | some op, some left, some right =>
    let decision := decide op left right
    ⟨routeCode decision.route, kindCode decision.kind, if decision.inverted then 1 else 0⟩
  | _, _, _ => ⟨0, 255, 0⟩

end ParserProofs.Runtime.JVMNullableFloatingEquality
