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

#if canImport(Testing)
@Suite
struct DoubleElseParsingTests {
    private func parse(_ source: String) -> DiagnosticEngine {
        let lexed = lex(source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
        _ = parser.parse()
        return lexed.diagnostics
    }

    @Test(arguments: [
        "if (a) 1 else 2 else 3",
        "if (a) { } else { } else { }",
        "if (a) 1 else 2; else 3",
        "if (a) if (b) 1 else 2 else 3 else 4",
    ])
    func rejectsSecondElseBranch(_ source: String) throws {
        let diagnostics = parse(source)
        let diagnostic = try #require(diagnostics.diagnostics.first {
            $0.code == "KSWIFTK-PARSE-0018" && $0.message == "Unexpected 'else' after if expression."
        })
        #expect(diagnostic.severity == .error)
    }

    @Test(arguments: [
        "if (a) 1 else 2",
        "if (a) { } else { }",
        "if (a) 1 else if (b) 2 else 3",
        "if (a) if (b) 1 else 2 else 3",
        "if (a) { if (b) 1 else 2 } else 3",
    ])
    func acceptsSingleElseAndElseIfChains(_ source: String) {
        let diagnostics = parse(source)
        #expect(diagnostics.diagnostics.isEmpty)
    }
}

@Suite
struct DuplicateFunKeywordParsingTests {
    @Test(arguments: [
        "fun tailrec fun tr(n: Int): Int = n",
        "fun private fun g() {}",
        "fun inline fun h() {}",
    ])
    func rejectsSecondFunKeywordBeforeFunctionName(_ source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)
        let diagnostics = context.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-PARSE-0002"
        }

        #expect(diagnostics.count >= 1)
        #expect(diagnostics.first?.severity == .error)
    }

    @Test
    func newlineSeparatedFunctionsStillRejectWithoutParseError() throws {
        let context = try semaContext(from: "fun tailrec\nfun tr(n: Int): Int = n", expecting: [.anySeverity("KSWIFTK-SEMA-0009", atLeast: true)], includeStdlib: false)

        #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0009" })
        assertNoDiagnostic("KSWIFTK-PARSE-0002", in: context)
    }

    @Test
    func normalFunctionsAndLocalFunctionsStayValid() throws {
        let source = """
        tailrec fun tr(n: Int): Int = if (n <= 0) 0 else tr(n - 1)
        private fun g() = 1
        fun outer() {
            fun inner() {}
        }
        """
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)

        assertNoDiagnostic("KSWIFTK-PARSE-0002", in: context)
        #expect(!context.diagnostics.hasError)
    }
}

@Suite
struct UnclosedDelimiterParsingTests {
    @Test(arguments: [
        "fun <T, V, R> compose(f: (V) -> R, g: (T) -> V): (T) -> R = { f(g(it) }",
        "fun f(x: Int) = x\nfun main() { println(f(21 }",
        "fun f(x: Int) = x\nfun main() {\n    val y = f(21\n}",
        "fun main() { val b = { println(1 }\n}",
        "fun main() { println(\"a\".trim( }",
        "fun main() { println(listOf<Int>( }",
    ])
    func reportsUnclosedCallParenthesis(_ source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)
        #expect(context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-PARSE-0015" && $0.severity == .error
        })
    }

    @Test(arguments: [
        "fun main() {\n    if (true) { println(\"a\")\n}",
        "fun main() {",
        "class C {\n    fun f() {}\n",
        "enum class E {\n    A, B;\n",
        "fun main() { run { println(1) }",
    ])
    func reportsUnclosedBlockAtEndOfFile(_ source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)
        #expect(context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-PARSE-0026" && $0.severity == .error
        })
    }

    @Test(arguments: [
        "fun f(x: Int) = x\nfun main() { println(f(21)) }",
        "fun main() {\n    if (true) { println(\"a\") }\n}",
        "fun main() { val b = { println(1) }\n    b() }",
        "class C {\n    fun f() {}\n}\nfun main() { C().f() }",
        "enum class E { A, B; }\nfun main() { println(E.A) }",
        "fun main() { run { println(1) } }",
    ])
    func acceptsBalancedDelimiters(_ source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)
        #expect(!context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-PARSE-0015" || $0.code == "KSWIFTK-PARSE-0026"
        })
    }
}
#endif
