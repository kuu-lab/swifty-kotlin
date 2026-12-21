import ParserProofs.MethodDescriptor

namespace ParserProofs.Tests.MethodDescriptor

open ParserProofs.MethodDescriptor

example : ends "(I[[Lpkg/C$Inner;)V".toUTF8 = #[2, 17, 19] := by decide +kernel
example : ends "()V".toUTF8 = #[3] := by decide +kernel
example : ends "(Lpkg/C)V".toUTF8 = #[] := by decide +kernel
example : ends "()[V".toUTF8 = #[] := by decide +kernel
example : ends "(V)I".toUTF8 = #[] := by decide +kernel
example : ends "()VI".toUTF8 = #[] := by decide +kernel

end ParserProofs.Tests.MethodDescriptor
