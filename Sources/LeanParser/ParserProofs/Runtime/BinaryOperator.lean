/-
Record-shaped binary operator resolution for the generated scalar binding.
-/
import ParserProofs.BinaryOperators

namespace ParserProofs.Runtime.BinaryOperator

open ParserProofs.BinaryOperators

structure Input where
  token : UInt8
  identifier : UInt8

structure Result where
  operatorCode : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  match binaryOperator (inputFromCode input.token.toNat) (identifierFromCode input.identifier.toNat) with
  | some op => ⟨UInt8.ofNat (operatorCode op)⟩
  | none => ⟨255⟩

end ParserProofs.Runtime.BinaryOperator
