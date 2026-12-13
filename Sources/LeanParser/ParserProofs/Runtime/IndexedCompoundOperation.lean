import ParserProofs.IndexedCompoundOperation

namespace ParserProofs.Runtime.IndexedCompoundOperation

open ParserProofs.BinaryOperators
open ParserProofs.IndexedCompoundOperation

structure Input where
  operation : UInt8
  elementKind : UInt8
  valueKind : UInt8
  resultKind : UInt8
  wrapResult : UInt8

structure Result where
  callee : UInt8
  elementConversion : UInt8
  valueConversion : UInt8
  resultConversion : UInt8

private def decodeKind : UInt8 → OperandKind
  | 1 => .string
  | 2 => .nullableString
  | 3 => .float
  | 4 => .double
  | 5 => .int
  | 6 => .long
  | 7 => .uint
  | 8 => .ulong
  | 9 => .byte
  | 10 => .short
  | 11 => .ubyte
  | 12 => .ushort
  | _ => .other

private def conversionCode : Conversion → UInt8
  | .identity => 0
  | .stringify => 1
  | .floatToDouble => 2
  | .intToFloat => 3
  | .intToDouble => 4
  | .longToFloat => 5
  | .longToDouble => 6
  | .toByte => 7
  | .toShort => 8
  | .toUByte => 9
  | .toUShort => 10

-- @describe scalar
def run (input : Input) : Result :=
  if input.operation > 5 then ⟨0, 0, 0, 0⟩
  else
    match binaryOperator (inputFromCode input.operation.toNat) .none with
    | some op =>
      let result := plan op (decodeKind input.elementKind) (decodeKind input.valueKind)
        (decodeKind input.resultKind) (input.wrapResult != 0)
      ⟨result.callee, conversionCode result.elementConversion,
        conversionCode result.valueConversion, conversionCode result.resultConversion⟩
    | none => ⟨0, 0, 0, 0⟩

end ParserProofs.Runtime.IndexedCompoundOperation
