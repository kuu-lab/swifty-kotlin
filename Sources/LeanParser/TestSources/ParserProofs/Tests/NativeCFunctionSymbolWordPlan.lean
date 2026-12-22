import ParserProofs.Runtime.NativeLinkerRuntime

set_option warningAsError true

namespace ParserProofs.Tests.NativeCFunctionSymbolWordPlan

open ParserProofs.Runtime

private def bytes (value : String) : Array UInt64 :=
  value.toUTF8.data.map UInt8.toUInt64

#guard (NativeJvmName.run ⟨#[]⟩).valid && (NativeJvmName.run ⟨#[]⟩).bytes.isEmpty
#guard (NativeJvmName.run ⟨#[0, 2, 34, 34, 3, 34, 120, 34, 1, 121]⟩).bytes == #[120]
#guard (NativeJvmName.run ⟨#[1, 376]⟩).bytes == #[120]
#guard !(NativeJvmName.run ⟨#[2, 65]⟩).valid
#guard !(NativeCFunctionSymbol.run ⟨#[]⟩).valid
#guard !(NativeCFunctionSymbol.run ⟨#[0, 0, 0]⟩).valid
#guard !(NativeCFunctionSymbol.run ⟨#[0, 0, 0, 0, 2, 65]⟩).valid
#guard (NativeCFunctionSymbol.run ⟨#[2147483648, 0, 0, 0, 2, 195, 169]⟩).bytes ==
  bytes "kk_fn___s2147483648__2xc3a9"
#guard (NativeCFunctionSymbol.run ⟨#[4294967295, 0, 0, 0]⟩).bytes == bytes "kk_fn___s1__"

end ParserProofs.Tests.NativeCFunctionSymbolWordPlan
