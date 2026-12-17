import ParserProofs.FrontendLiterals

namespace ParserProofs.IntegerLiteral

private abbrev check (kind : Kind) (spelling : String) (expected : Result) : Prop :=
  decode kind spelling.toUTF8.toList = expected

example : check .int "2_147_483_647" (.int 2147483647) := by decide +kernel
example : check .int "0X8000_0000" (.long 2147483648) := by decide +kernel
example : check .int "-0x8000_0000" (.int (-2147483648)) := by decide +kernel
example : check .int "-2147483649" (.long (-2147483649)) := by decide +kernel
example : check .long "0B1l" (.long 1) := by decide +kernel
example : check .int "9223372036854775807" (.long 9223372036854775807) := by decide +kernel
example : check .int "9223372036854775808" .signedOverflow := by decide +kernel
example : check .long "-0x8000_0000_0000_0000L" (.long (-9223372036854775808)) := by decide +kernel
example : check .long "-9223372036854775809L" .signedOverflow := by decide +kernel
example : check .uint "0xFFFF_FFFFu" (.uint 4294967295) := by decide +kernel
example : check .uint "4294967296U" (.ulong 4294967296) := by decide +kernel
example : check .ulong "0b1uL" (.ulong 1) := by decide +kernel
example : check .ulong "0xFFFF_FFFF_FFFF_FFFFUL" (.ulong 18446744073709551615) := by decide +kernel
example : check .ulong "0x1_0000_0000_0000_0000uL" .invalidMagnitude := by decide +kernel
example : check .int "18446744073709551616" .invalidMagnitude := by decide +kernel
example : check .int "0x_" .invalidMagnitude := by decide +kernel
example : check .ulong "0B_UL" .invalidMagnitude := by decide +kernel
example : check .long "1.2e-3L" (.long 123) := by decide +kernel
example : isIntMinMagnitude "0X8000_0000".toUTF8.toList = true := by decide +kernel
example : isIntMinMagnitude "0o2147483648".toUTF8.toList = false := by decide +kernel

end ParserProofs.IntegerLiteral
