import ParserProofs.Runtime.NativeLinkerRuntime

section
set_option warningAsError true

namespace ParserProofs.Tests.NativeAssignmentTargetsWordPlan

open ParserProofs.Runtime.NativeAssignmentTargetsFFI

private def noneTarget : UInt64 := 18446744073709551615

#guard (run ⟨#[0]⟩).targets == #[0, 0]
#guard (run ⟨#[3, 2, 4, 4, 4, noneTarget, 4294967295, 3, 4, noneTarget]⟩).targets ==
  #[3, 2, 4, 4, 1, 4294967295, 1, 4, 2, 4, 4294967295]
#guard (run ⟨#[1, 0, noneTarget, noneTarget]⟩).targets == #[1, 0, 0]
#guard (run ⟨#[1, 2, noneTarget, 7]⟩).targets == #[1, 1, 7, 1, 7]
#guard !(run ⟨#[]⟩).valid
#guard !(run ⟨#[1, 2, 4]⟩).valid
#guard !(run ⟨#[1, 2, 4294967296, noneTarget]⟩).valid
#guard !(run ⟨#[1, 1, noneTarget, noneTarget]⟩).valid
#guard !(run ⟨#[1, 3, 2, 4]⟩).valid
#guard !(run ⟨#[1, 0, 2, noneTarget]⟩).valid
#guard !(run ⟨#[1, 5, noneTarget, noneTarget]⟩).valid

end ParserProofs.Tests.NativeAssignmentTargetsWordPlan

end

section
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

end

section
set_option warningAsError true

namespace ParserProofs.Tests.NativeVTableRootABIWordPlan

open ParserProofs.Runtime.NativeVTableRootABIFFI

#guard (run ⟨#[0, 0]⟩).valid && (run ⟨#[0, 0]⟩).selection == 0
#guard (run ⟨#[2, 3, 2, 1, 30, 1, 2, 3, 1, 1, 2, 0, 99, 1]⟩).selection == 2
#guard (run ⟨#[2, 3, 2, 3, 1, 1, 2, 3, 2, 1, 2, 3, 2, 1]⟩).selection == 2
#guard (run ⟨#[2, 2, 3, 2, 1, 1, 2, 3, 2, 0]⟩).selection == 0
#guard (run ⟨#[2, 2, 2, 3, 4294967295, 1, 2, 3, 18446744073709551615, 1]⟩).selection == 2
#guard !(run ⟨#[]⟩).valid
#guard !(run ⟨#[2, 1, 2, 3, 1]⟩).valid
#guard !(run ⟨#[2, 1, 2, 3, 1, 2]⟩).valid
#guard !(run ⟨#[2, 18446744073709551615]⟩).valid

end ParserProofs.Tests.NativeVTableRootABIWordPlan

end
