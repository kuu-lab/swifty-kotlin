import ParserProofs.Runtime.NativeLinkerRuntime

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
