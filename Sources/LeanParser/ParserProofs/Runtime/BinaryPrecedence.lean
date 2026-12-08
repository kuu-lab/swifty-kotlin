/-
Record-shaped binary operator precedence for the generated scalar binding.
-/
import ParserProofs.BinaryOperators

namespace ParserProofs.Runtime.BinaryPrecedence

open ParserProofs.BinaryOperators

structure Input where
  op : UInt8

structure Result where
  precedence : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  ⟨match input.op.toNat with
  | 1 => UInt8.ofNat (precedence .add) | 2 => UInt8.ofNat (precedence .subtract)
  | 3 => UInt8.ofNat (precedence .multiply) | 4 => UInt8.ofNat (precedence .divide)
  | 5 => UInt8.ofNat (precedence .modulo) | 6 => UInt8.ofNat (precedence .equal)
  | 7 => UInt8.ofNat (precedence .notEqual) | 8 => UInt8.ofNat (precedence .identityEqual)
  | 9 => UInt8.ofNat (precedence .notIdentityEqual) | 10 => UInt8.ofNat (precedence .lessThan)
  | 11 => UInt8.ofNat (precedence .lessOrEqual) | 12 => UInt8.ofNat (precedence .greaterThan)
  | 13 => UInt8.ofNat (precedence .greaterOrEqual) | 14 => UInt8.ofNat (precedence .logicalAnd)
  | 15 => UInt8.ofNat (precedence .logicalOr) | 16 => UInt8.ofNat (precedence .elvis)
  | 17 => UInt8.ofNat (precedence .rangeTo) | 18 => UInt8.ofNat (precedence .rangeUntil)
  | 19 => UInt8.ofNat (precedence .downTo) | 20 => UInt8.ofNat (precedence .step)
  | 21 => UInt8.ofNat (precedence .bitwiseAnd) | 22 => UInt8.ofNat (precedence .bitwiseOr)
  | 23 => UInt8.ofNat (precedence .bitwiseXor) | 24 => UInt8.ofNat (precedence .shl)
  | 25 => UInt8.ofNat (precedence .shr) | 26 => UInt8.ofNat (precedence .ushr)
  | _ => 255⟩

end ParserProofs.Runtime.BinaryPrecedence
