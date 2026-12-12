import ParserProofs.ConstMemberFold

namespace ParserProofs.Runtime.ConstMemberFold

open ParserProofs.ConstMemberFold

structure Input where
  operation : UInt8
  receiver : UInt8
  arity : UInt8
  argument : UInt8
  exactArgument : UInt8
  spread : UInt8
  calleePath : UInt8
  sourceBacked : UInt8
  synthetic : UInt8
  syntheticStub : UInt8
  function : UInt8
  comparableOwner : UInt8
  extensionReceiver : UInt8
  declaredReceiver : UInt8
  parameters : UInt8
  resultType : UInt8
  propertyPath : UInt8
  sourceBackedProperty : UInt8
  propertyReceiver : UInt8

structure Result where
  allowed : UInt8

private def decodeOperation : UInt8 → Operation
  | 1 => .indexedGet
  | 2 => .plus
  | 3 => .length
  | 4 => .get
  | 5 => .code
  | 6 => .toInt
  | 7 => .toLong
  | 8 => .toFloat
  | 9 => .toDouble
  | 10 => .toChar
  | 11 => .compareTo
  | 12 => .toString
  | 13 => .unaryPlus
  | 14 => .unaryMinus
  | 15 => .not
  | 16 => .inv
  | 17 => .and
  | 18 => .or
  | 19 => .xor
  | 20 => .shl
  | 21 => .shr
  | 22 => .ushr
  | 23 => .minus
  | 24 => .times
  | 25 => .div
  | 26 => .rem
  | 27 => .mod
  | 28 => .floorDiv
  | 29 => .toByte
  | 30 => .toShort
  | _ => .other

private def decodeValueType : UInt8 → ValueType
  | 1 => .boolean
  | 2 => .byte
  | 3 => .short
  | 4 => .int
  | 5 => .long
  | 6 => .float
  | 7 => .double
  | 8 => .char
  | 9 => .string
  | 10 => .ubyte
  | 11 => .ushort
  | 12 => .uint
  | 13 => .ulong
  | _ => .other

private def decodeSymbolPath : UInt8 → SymbolPath
  | 1 => .missing
  | 2 => .kotlin
  | 3 => .kotlinText
  | 4 => .kotlinString
  | 5 => .kotlinComparable
  | _ => .other

private def decodeParameterList : UInt8 → ParameterList
  | 1 => .empty
  | 2 => .int
  | 3 => .string
  | 4 => .other
  | _ => .unavailable

-- @describe scalar
def run (input : Input) : Result :=
  let facts : CallFacts := {
    operation := decodeOperation input.operation
    receiver := decodeValueType input.receiver
    arity := input.arity.toNat
    argument := decodeValueType input.argument
    exactArgument := input.exactArgument != 0
    spread := input.spread != 0
    calleePath := decodeSymbolPath input.calleePath
    sourceBacked := input.sourceBacked != 0
    synthetic := input.synthetic != 0
    syntheticStub := input.syntheticStub != 0
    function := input.function != 0
    comparableOwner := input.comparableOwner != 0
    extensionReceiver := input.extensionReceiver != 0
    declaredReceiver := decodeValueType input.declaredReceiver
    parameters := decodeParameterList input.parameters
    resultType := decodeValueType input.resultType
    propertyPath := decodeSymbolPath input.propertyPath
    sourceBackedProperty := input.sourceBackedProperty != 0
    propertyReceiver := decodeValueType input.propertyReceiver
  }
  ⟨(canFold facts).toUInt8⟩

end ParserProofs.Runtime.ConstMemberFold
