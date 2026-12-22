import ParserProofs.Runtime.NativeLinkerRuntime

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
