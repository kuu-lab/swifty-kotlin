import ParserProofs.Runtime.DiagnosticOrder

namespace ParserProofs.Tests.DiagnosticOrder

open ParserProofs.Runtime.DiagnosticOrder

example :
    (run ⟨#[1, 0, 0, 0, 0, 0,
            0, 4, 9, 1, 3, 8,
            0, 4, 9, 1, 3, 8,
            0, 4, 9, 1, 3, 7,
            0, 4, 9, 1, 2, 9,
            0, 4, 9, 0, 9, 9,
            0, 4, 8, 3, 9, 9,
            0, 3, 9, 3, 9, 9]⟩).indices = #[7, 6, 5, 4, 3, 1, 2, 0] := by native_decide

example : (run ⟨#[0, 1, 2]⟩).indices = #[] := by decide

end ParserProofs.Tests.DiagnosticOrder
