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

namespace ParserProofs.Tests.JVMLoweredConstructor

open ParserProofs.JVMLoweredConstructor

example : visibility 4 = some true := by decide
example : visibility 6 = some false := by decide
example : visibility 8 = none := by decide
example : (plan "(IJ)V".toUTF8 ⟨#[0, 2]⟩ 2).map (·.defaults) = some #[0, 1] := by decide +kernel
example : (plan "(I)V".toUTF8 ⟨#[0]⟩ 1).isNone := by decide +kernel
example : (plan "(I)I".toUTF8 ⟨#[2]⟩ 1).isNone := by decide +kernel
example : (plan "(I)V".toUTF8 ⟨#[2, 0]⟩ 2).isNone := by decide +kernel
example : (plan "(I)V".toUTF8 ⟨#[2]⟩ 0).isNone := by decide +kernel
example : (plan "(ILkotlin/jvm/internal/DefaultConstructorMarker;)V".toUTF8 ⟨#[0]⟩ 1).map
    (fun result => (result.descriptorPrefix, result.defaults)) = some (2, #[0]) := by decide +kernel

end ParserProofs.Tests.JVMLoweredConstructor
