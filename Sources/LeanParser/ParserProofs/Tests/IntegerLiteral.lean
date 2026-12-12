import ParserProofs.FrontendLiterals

namespace ParserProofs.IntegerLiteral

private abbrev check (kind : Kind) (spelling : String) (expected : Result) : Prop :=
  decode kind spelling.toUTF8.toList = expected

example : check .int "2_147_483_647" (.int 2147483647) := by native_decide
example : check .int "0X8000_0000" (.long 2147483648) := by native_decide
example : check .int "-0x8000_0000" (.int (-2147483648)) := by native_decide
example : check .int "-2147483649" (.long (-2147483649)) := by native_decide
example : check .long "0B1l" (.long 1) := by native_decide
example : check .int "9223372036854775807" (.long 9223372036854775807) := by native_decide
example : check .int "9223372036854775808" .signedOverflow := by native_decide
example : check .long "-0x8000_0000_0000_0000L" (.long (-9223372036854775808)) := by native_decide
example : check .long "-9223372036854775809L" .signedOverflow := by native_decide
example : check .uint "0xFFFF_FFFFu" (.uint 4294967295) := by native_decide
example : check .uint "4294967296U" (.ulong 4294967296) := by native_decide
example : check .ulong "0b1uL" (.ulong 1) := by native_decide
example : check .ulong "0xFFFF_FFFF_FFFF_FFFFUL" (.ulong 18446744073709551615) := by native_decide
example : check .ulong "0x1_0000_0000_0000_0000uL" .invalidMagnitude := by native_decide
example : check .int "18446744073709551616" .invalidMagnitude := by native_decide
example : check .int "0x_" .invalidMagnitude := by native_decide
example : check .ulong "0B_UL" .invalidMagnitude := by native_decide
example : check .long "1.2e-3L" (.long 123) := by native_decide
example : isIntMinMagnitude "0X8000_0000".toUTF8.toList = true := by native_decide
example : isIntMinMagnitude "0o2147483648".toUTF8.toList = false := by native_decide

end ParserProofs.IntegerLiteral
