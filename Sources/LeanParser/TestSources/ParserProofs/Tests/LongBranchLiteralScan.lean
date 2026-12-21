import ParserProofs.Runtime.FrontendLiteralsRuntime

open ParserProofs.Runtime.LongBranchLiteralScan

#guard (run ⟨#[], 0⟩).valid
#guard (run ⟨#[], 0⟩).indices.isEmpty
#guard !(run ⟨#[0], 2⟩).valid
#guard !(run ⟨#[4], 0⟩).valid
#guard (run ⟨#[0, 2, 1], 3⟩).indices == #[1]
#guard (run ⟨#[0, 2, 3], 3⟩).indices.isEmpty
#guard (run ⟨#[0, 2, 3], 2⟩).indices == #[1]
