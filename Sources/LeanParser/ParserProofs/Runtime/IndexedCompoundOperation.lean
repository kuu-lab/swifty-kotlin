import ParserProofs.IndexedCompoundOperation

namespace ParserProofs.Runtime.IndexedCompoundOperation

open ParserProofs.BinaryOperators
open ParserProofs.IndexedCompoundOperation

structure Input where
  operation : UInt8
  elementKind : OperandKind
  valueKind : OperandKind
  resultKind : OperandKind
  wrapResult : Bool

structure Result where
  callee : UInt8
  elementConversion : Conversion
  valueConversion : Conversion
  resultConversion : Conversion

-- @describe scalar
def run (input : Input) : Result :=
  if input.operation > 5 then ⟨0, .identity, .identity, .identity⟩
  else
    match binaryOperator (inputFromCode input.operation.toNat) .none with
    | some op =>
      let result := plan op input.elementKind input.valueKind input.resultKind input.wrapResult
      ⟨result.callee, result.elementConversion, result.valueConversion, result.resultConversion⟩
    | none => ⟨0, .identity, .identity, .identity⟩

end ParserProofs.Runtime.IndexedCompoundOperation
