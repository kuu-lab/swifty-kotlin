import ParserProofs.LSPProtocolPlans
import ParserProofs.Runtime.DiagnosticOrder

section

/- Original module: DiagnosticJSON. -/

set_option warningAsError true

namespace ParserProofs.Tests.DiagnosticJSON

open ParserProofs.DiagnosticJSON

example : quote "" = "\"\"" := by native_decide

example :
    quote (String.ofList ((List.range 32).map Char.ofNat)) =
      ("\"\\u0000\\u0001\\u0002\\u0003\\u0004\\u0005\\u0006\\u0007\\b\\t\\n\\u000B\\f\\r\\u000E\\u000F" ++
        "\\u0010\\u0011\\u0012\\u0013\\u0014\\u0015\\u0016\\u0017\\u0018\\u0019\\u001A\\u001B\\u001C\\u001D\\u001E\\u001F\"") := by
  native_decide

example : quote "é/é/日本語/😀/\"/\\" = "\"é/é/日本語/😀/\\\"/\\\\\"" := by native_decide

end ParserProofs.Tests.DiagnosticJSON

end

section

/- Original module: DiagnosticOrder. -/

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

end
