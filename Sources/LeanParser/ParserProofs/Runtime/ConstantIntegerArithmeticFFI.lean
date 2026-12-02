import ParserProofs.ConstantIntegerArithmetic
import Init.Data.UInt.Basic

namespace ParserProofs.Runtime.ConstantIntegerArithmeticFFI

open ParserProofs.ConstantIntegerArithmetic

private def decodeWidth : UInt8 → Option Width
  | 32 => some .int32
  | 64 => some .int64
  | _ => none

private def decodeOperation : UInt8 → Option Operation
  | 0 => some .add
  | 1 => some .subtract
  | 2 => some .multiply
  | 3 => some .divide
  | 4 => some .remainder
  | 5 => some .bitwiseAnd
  | 6 => some .bitwiseOr
  | 7 => some .bitwiseXor
  | 8 => some .shl
  | 9 => some .shr
  | 10 => some .ushr
  | _ => none

@[export kswiftk_lean_constant_integer_evaluate]
def evaluateBits (widthCode opCode : UInt8) (lhs rhs : UInt64) : Option UInt64 := do
  let width ← decodeWidth widthCode
  let op ← decodeOperation opCode
  let result ← evaluate width op lhs.toBitVec rhs.toBitVec
  return UInt64.ofBitVec (result.signExtend 64)

end ParserProofs.Runtime.ConstantIntegerArithmeticFFI
