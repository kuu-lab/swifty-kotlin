import ParserProofs.Runtime.LSPCodeActionSourceRoute

namespace ParserProofs.Tests.LSPCodeActionSourceRoute

open ParserProofs.Runtime.LSPCodeActionSourceRoute

example : select true "KSWIFTK-SEMA-OVERRIDE" = .explicitEdits := by decide
example : select true "unknown" = .explicitEdits := by decide
example : select false "KSWIFTK-SEMA-OVERRIDE" = .insertOverride := by decide
example : select false "KSWIFTK-SEMA-0080" = .removeConst := by decide
example : select false "KSWIFTK-SEMA-00800" = .none := by decide

end ParserProofs.Tests.LSPCodeActionSourceRoute
