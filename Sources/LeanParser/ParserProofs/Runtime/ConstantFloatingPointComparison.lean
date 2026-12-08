import ParserProofs.ConstantFloatingPointComparison

namespace ParserProofs.Runtime.ConstantFloatingPointComparison

open ParserProofs.ConstantFloatingPointComparison

structure Input where
  widthCode : UInt8
  semanticsCode : UInt8
  opCode : UInt8
  lhs : UInt64
  rhs : UInt64

structure Result where
  valid : UInt8
  value : UInt8

private def decodeFormat : UInt8 → Option Format
  | 32 => some .binary32
  | 64 => some .binary64
  | _ => none

private def decodeSemantics : UInt8 → Option Semantics
  | 0 => some .ieee754
  | 1 => some .constantEvaluation
  | _ => none

private def decodeComparison : UInt8 → Option Comparison
  | 0 => some .equal
  | 1 => some .notEqual
  | 2 => some .lessThan
  | 3 => some .lessOrEqual
  | 4 => some .greaterThan
  | 5 => some .greaterOrEqual
  | _ => none

-- @describe word
def run (input : Input) : Result :=
  match decodeFormat input.widthCode, decodeSemantics input.semanticsCode with
  | some format, some semantics =>
    if input.opCode == 6 then
      match totalOrder format input.lhs input.rhs with
      | .lt => ⟨1, 0⟩
      | .eq => ⟨1, 1⟩
      | .gt => ⟨1, 2⟩
    else
      match decodeComparison input.opCode with
      | some op => ⟨1, if op.matches (order semantics format input.lhs input.rhs) then 1 else 0⟩
      | none => ⟨0, 0⟩
  | _, _ => ⟨0, 0⟩

end ParserProofs.Runtime.ConstantFloatingPointComparison
