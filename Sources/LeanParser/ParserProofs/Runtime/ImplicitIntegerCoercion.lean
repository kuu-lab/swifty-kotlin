import ParserProofs.FrontendLiterals

namespace ParserProofs.Runtime.ImplicitIntegerCoercion

open ParserProofs.IntegerLiteral

structure Input where
  target : UInt8
  valueBits : UInt64

structure Result where
  literal : UInt8

private def decodeTarget : UInt8 → Option UnsignedKind
  | 1 => some .ubyte
  | 2 => some .ushort
  | 3 => some .uint
  | 4 => some .ulong
  | _ => none

-- @describe scalar
def run (input : Input) : Result :=
  let literal := (decodeTarget input.target).bind fun target =>
    coerceSigned target input.valueBits.toInt64.toInt
  ⟨match literal with
   | none => 0
   | some .int => 1
   | some .uint => 2
   | some .ulong => 3⟩

end ParserProofs.Runtime.ImplicitIntegerCoercion
