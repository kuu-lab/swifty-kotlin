import ParserProofs.FrontendLiterals

namespace ParserProofs.Runtime.ImplicitIntegerCoercion

open ParserProofs.IntegerLiteral

structure Input where
  target : Option UnsignedKind
  valueBits : UInt64

structure Result where
  literal : Option CoercionLiteral

-- @describe scalar
def run (input : Input) : Result :=
  ⟨input.target.bind fun target => coerceSigned target input.valueBits.toInt64.toInt⟩

end ParserProofs.Runtime.ImplicitIntegerCoercion
