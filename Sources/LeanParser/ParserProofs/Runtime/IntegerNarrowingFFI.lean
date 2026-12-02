import ParserProofs.IntegerNarrowing

set_option warningAsError true

namespace ParserProofs.Runtime.IntegerNarrowingFFI

open ParserProofs.IntegerNarrowing

private def decodeOperation : UInt8 → Operation
  | 1 => .add
  | 2 => .sub
  | 3 => .arithmetic
  | 4 => .inv
  | 5 => .shl
  | 6 => .shr
  | 7 => .ushr
  | _ => .other

private def decodeResultKind : UInt8 → ResultKind
  | 1 => .byte
  | 2 => .short
  | 3 => .int
  | 4 => .long
  | 5 => .ubyte
  | 6 => .ushort
  | 7 => .uint
  | 8 => .ulong
  | 9 => .char
  | _ => .other

private def shiftTag : Option ShiftCallee → UInt16
  | none => 0
  | some .ishl => 1
  | some .ishr => 2
  | some .iushr => 3
  | some .lshl => 4
  | some .lshr => 5
  | some .lushr => 6

private def wrapperTag : Option Wrapper → UInt16
  | none => 0
  | some .intNarrow => 1
  | some .uintNarrow => 2
  | some .intToUByte => 3
  | some .intToUShort => 4
  | some .intToChar => 5

-- Low byte: shift replacement. High byte: result wrapper. Zero keeps the call.
@[export kswiftk_lean_parser_integer_narrowing_plan]
def packedPlan (operation resultKind : UInt8) : UInt16 :=
  let plan := selectPlan (decodeOperation operation) (decodeResultKind resultKind)
  shiftTag plan.shift ||| (wrapperTag plan.wrapper <<< 8)

end ParserProofs.Runtime.IntegerNarrowingFFI
