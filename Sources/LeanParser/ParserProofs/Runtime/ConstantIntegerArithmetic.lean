/-
Record-shaped constant integer arithmetic for the generated word binding.
-/
import ParserProofs.ConstantIntegerArithmetic

namespace ParserProofs.Runtime.ConstantIntegerArithmetic

structure Input where
  widthCode : UInt8
  opCode : UInt8
  lhs : UInt64
  rhs : UInt64

structure Result where
  valid : UInt8
  value : UInt64

private def decodeWidth : UInt8 → Option ParserProofs.ConstantIntegerArithmetic.Width
  | 32 => some .int32
  | 64 => some .int64
  | _ => none

private def decodeOperation : UInt8 → Option ParserProofs.ConstantIntegerArithmetic.Operation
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
  | 11 => some .signedNarrow
  | 12 => some .unsignedNarrow
  | 13 => some .narrowedShr
  | _ => none

-- @describe word
def run (input : Input) : Result :=
  match decodeWidth input.widthCode, decodeOperation input.opCode with
  | some width, some op =>
    match ParserProofs.ConstantIntegerArithmetic.evaluateWord width op input.lhs.toBitVec input.rhs.toBitVec with
    | some result => ⟨1, UInt64.ofBitVec result⟩
    | none => ⟨0, 0⟩
  | _, _ => ⟨0, 0⟩

end ParserProofs.Runtime.ConstantIntegerArithmetic
