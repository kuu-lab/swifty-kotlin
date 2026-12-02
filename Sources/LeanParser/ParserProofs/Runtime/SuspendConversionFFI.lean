import ParserProofs.SuspendConversion

set_option warningAsError true

namespace ParserProofs.Runtime.SuspendConversionFFI

open ParserProofs

/-- Input: bit 0 = target is suspend function type; bits 1-3 = source kind
    (0 functionType, 1 classDirectFunction, 2 classInheritedOnly, 3 classNoFunction,
    4 other); bit 4 = source function isSuspend; bit 5 = source function nonNull.
    Output: 0 reject, 1 useDirect, 2 useInherited. -/
@[export kswiftk_lean_suspend_conversion_decide]
def decide (flags : UInt64) : UInt64 :=
  let targetIsSuspendFunction := flags % 2 == 1
  let kindTag := (flags / 2) % 8
  let isSuspend := (flags / 16) % 2 == 1
  let nonNull := (flags / 32) % 2 == 1
  let source :=
    match kindTag with
    | 0 => ConversionSource.functionType isSuspend nonNull
    | 1 => ConversionSource.classDirectFunction nonNull
    | 2 => .classInheritedOnly
    | 3 => .classNoFunction
    | _ => .other
  match conversionDecision targetIsSuspendFunction source with
  | .reject => 0
  | .useDirect => 1
  | .useInherited => 2

end ParserProofs.Runtime.SuspendConversionFFI
