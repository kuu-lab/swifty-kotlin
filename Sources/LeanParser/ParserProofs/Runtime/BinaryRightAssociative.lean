/-
Record-shaped binary operator right-associativity for the generated scalar binding.
-/
import ParserProofs.BinaryOperators

namespace ParserProofs.Runtime.BinaryRightAssociative

structure Input where
  operator : UInt8

structure Result where
  rightAssociative : UInt8

def run (input : Input) : Result :=
  ⟨if input.operator.toNat == 16 then 1 else 0⟩

end ParserProofs.Runtime.BinaryRightAssociative
