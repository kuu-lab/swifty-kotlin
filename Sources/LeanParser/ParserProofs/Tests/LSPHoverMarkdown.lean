import ParserProofs.Runtime.LSPHoverMarkdown

namespace ParserProofs.Tests.LSPHoverMarkdown

open ParserProofs.Runtime.LSPHoverMarkdown

example : render none (some "property") none = none := by decide
example : render none none (some "Int") = some "```kotlin\nInt\n```" := by decide
example : render (some "名前") (some "property") (some "String") =
    some "```kotlin\n名前: String\n```\n\nproperty" := by decide
example : render (some "f") none none = some "```kotlin\nf\n```" := by decide
example : (run ⟨ByteArray.mk #[255], some 1, none, none⟩).present =
    false := by decide

example : (run ⟨"unused".toUTF8, some 1, none, none⟩).present = false := by decide

end ParserProofs.Tests.LSPHoverMarkdown
