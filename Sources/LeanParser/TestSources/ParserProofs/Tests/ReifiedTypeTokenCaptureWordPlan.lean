import ParserProofs.Runtime.ReifiedTypeTokenCaptureFFI

set_option warningAsError true

namespace ParserProofs.Tests.ReifiedTypeTokenCaptureWordPlan

open ParserProofs.Runtime.ReifiedTypeTokenCaptureFFI

#guard (run ⟨#[0, 0]⟩).valid && (run ⟨#[0, 0]⟩).symbols.isEmpty
#guard (run ⟨#[1, 1, 0, 1, 4294967295, 1, 0]⟩).symbols == #[4294967295]
#guard (run ⟨#[1, 1, 0, 1, 17, 0, 0]⟩).valid && (run ⟨#[1, 1, 0, 1, 17, 0, 0]⟩).symbols.isEmpty
#guard (run ⟨#[1, 3, 0, 2, 0, 0, 3, 0, 0, 1, 1, 2, 2, 1, 42, 1, 0, 1, 41, 1, 0]⟩).symbols == #[42, 41]
#guard !(run ⟨#[1, 1, 1, 1, 42, 1, 0]⟩).valid
#guard !(run ⟨#[1, 1, 0, 1, 4294967296, 1, 0]⟩).valid
#guard !(run ⟨#[1, 1, 0, 1, 42, 2, 0]⟩).valid
#guard !(run ⟨#[1, 1, 0, 1, 42, 1]⟩).valid
#guard !(run ⟨#[0, 0, 0]⟩).valid

end ParserProofs.Tests.ReifiedTypeTokenCaptureWordPlan
