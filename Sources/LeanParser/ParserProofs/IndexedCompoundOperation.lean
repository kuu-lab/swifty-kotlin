import ParserProofs.FrontendOperators

namespace ParserProofs.IndexedCompoundOperation

open ParserProofs.BinaryOperators

inductive OperandKind where
  | other | string | nullableString | float | double
  | int | long | uint | ulong | byte | short | ubyte | ushort
  deriving DecidableEq

inductive Conversion where
  | identity | stringify | floatToDouble | intToFloat | intToDouble
  | longToFloat | longToDouble | toByte | toShort | toUByte | toUShort
  deriving DecidableEq

structure Plan where
  callee : UInt8
  elementConversion : Conversion := .identity
  valueConversion : Conversion := .identity
  resultConversion : Conversion := .identity
  deriving DecidableEq

private def OperandKind.unsigned : OperandKind → Bool
  | .uint | .ulong | .ubyte | .ushort => true
  | _ => false

private def floatingConversion : OperandKind → OperandKind → Conversion
  | .double, .float => .floatToDouble
  | .float, .int | .float, .byte | .float, .short => .intToFloat
  | .double, .int | .double, .byte | .double, .short => .intToDouble
  | .float, .long => .longToFloat
  | .double, .long => .longToDouble
  | _, _ => .identity

private def writeBackConversion : OperandKind → Conversion
  | .byte => .toByte
  | .short => .toShort
  | .ubyte => .toUByte
  | .ushort => .toUShort
  | _ => .identity

private def arithmeticCallee (op : BinaryOperator) (element : OperandKind) : UInt8 :=
  let operation := UInt8.ofNat (operatorCode op)
  match element with
  | .float => operation + 5
  | .double => operation + 10
  | _ =>
    match op with
    | .divide => if element.unsigned then 16 else operation
    | .modulo => if element.unsigned then 17 else operation
    | _ => operation

def plan (op : BinaryOperator) (element value result : OperandKind)
    (wrapResult : Bool) : Plan :=
  if op == .add && (element == .string || element == .nullableString) then
    { callee := 18
      elementConversion := if element == .string then .identity else .stringify
      valueConversion := if value == .string then .identity else .stringify }
  else
    { callee := arithmeticCallee op element
      valueConversion := floatingConversion element value
      resultConversion := if wrapResult then writeBackConversion result else .identity }

theorem nullable_string_converts_both_operands :
    plan .add .nullableString .nullableString .nullableString false =
      { callee := 18, elementConversion := .stringify, valueConversion := .stringify } := rfl

theorem float_widening_precedes_double_arithmetic :
    plan .multiply .double .float .double true =
      { callee := 13, valueConversion := .floatToDouble } := rfl

theorem unsigned_remainder_wraps_narrow_result :
    plan .modulo .ubyte .ubyte .ubyte true =
      { callee := 17, resultConversion := .toUByte } := rfl

theorem unsigned_division_uses_unsigned_callee (element value result : OperandKind)
    (wrapResult : Bool) (unsigned : element.unsigned = true) :
    (plan .divide element value result wrapResult).callee = 16 := by
  cases element <;> simp_all [OperandKind.unsigned, plan, arithmeticCallee, operatorCode]

end ParserProofs.IndexedCompoundOperation
