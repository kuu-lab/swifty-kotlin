@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct StrayAtSignParsingTests {
    @Test
    func duplicateAtSignAfterLabelIsRejected() throws {
        let source = "fun main() { x@@ }"
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)

        #expect(context.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-PARSE-0001"
        }, "Expected a syntax diagnostic for the second '@': \(context.diagnostics.diagnostics)")
    }
}

#if canImport(Testing)
@Suite
struct FunModifierAfterFunKeywordTests {
    @Test
    func rejectsModifierWrittenAfterFunKeyword() throws {
        let ctx = makeContextFromSource("""
        fun infix f(x: Int) = x
        fun main() { println(f(1)) }
        """, includeStdlib: false)
        try runFrontend(ctx)

        let errors = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-PARSE-0002" }
        #expect(errors.count == 1)
        #expect(errors.first?.message == "Expecting '('.")
    }

    @Test
    func keepsValidInfixDeclaration() throws {
        let ctx = makeContextFromSource("""
        infix fun Int.f(x: Int) = this + x
        fun main() { println(1 f 2) }
        """, includeStdlib: false)
        try runFrontend(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}
#endif
