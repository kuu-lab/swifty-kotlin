@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RegexPatternPropertyTests {
    @Test func patternResolvesAsAPropertyThroughSafeCalls() throws {
        let ctx = try semaContext(from: """
        fun text(regex: Regex): String = regex.pattern
        fun safeText(regex: Regex?): String? = regex?.pattern
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(ctx.errorDiagnostics.isEmpty)
    }

    @Test func patternCannotBeCalledAsAFunction() throws {
        _ = try semaContext(from: """
        fun invalid(regex: Regex) { regex.pattern() }
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "pattern")],
            includeStdlib: true, allowDefaultStdlibLibrary: true)
    }
}
