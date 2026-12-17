#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendCharPredicatesTests {

    @Test
    func testCodegenCharPredicateHelpersMatchExpectedOutput() throws {
        let source = """
        fun main() {
            println('A'.isLetter())
            println('1'.isDigit())
            println(' '.isWhitespace())
            println('7'.isLetterOrDigit())
        }
        """

        try assertKotlinOutput(source, moduleName: "CharPredicatesRuntime", expected: "true\ntrue\ntrue\ntrue\n")
    }

    @Test
    func testCodegenCharIsIdentifierIgnorableMatchesExpectedOutput() throws {
        let source = """
        fun main() {
            println('\\u00AD'.isIdentifierIgnorable())
            println('A'.isIdentifierIgnorable())
        }
        """

        try assertKotlinOutput(source, moduleName: "CharIsIdentifierIgnorableRuntime", expected: "true\nfalse\n")
    }

    @Test
    func testCodegenCharIsSurrogateMatchesExpectedOutput() throws {
        let source = """
        fun main() {
            println('\\uD800'.isSurrogate())
            println('\\uDFFF'.isSurrogate())
            println('A'.isSurrogate())
        }
        """
        try assertKotlinOutput(source, moduleName: "CharIsSurrogateRuntime", expected: "true\ntrue\nfalse\n")
    }

    @Test
    func testCodegenCharIsTitleCaseMatchesExpectedOutput() throws {
        let source = """
        fun main() {
            println('\\u01C5'.isTitleCase())
            println('A'.isTitleCase())
        }
        """

        try assertKotlinOutput(source, moduleName: "CharIsTitleCaseRuntime", expected: "true\nfalse\n")
    }

    @Test
    func testCodegenCharCaseConversionHelpersHandleUnicodeMappings() throws {
        let source = """
        fun main() {
            println('ß'.uppercase())
            println('ǆ'.titlecase())
            println('İ'.lowercase())
        }
        """

        try assertKotlinOutput(source, moduleName: "CharCaseConversionRuntime", expected: "SS\nǅ\ni̇\n")
    }

    @Test(arguments: [false, true])
    func testCodegenCharJavaIdentifierStart(useArtifact: Bool) throws {
        let source = #"""
        import java.lang.Character as JCharacter

        fun main() {
            val inputs = charArrayOf('A', 'z', '0', '_', '$', '\u03a3', '\u2160', '\u203f',
                '\u20ac', '\u0300', '\u20dd', '\u034f', '\u0000', '\u00ad', '\ud800', '\udfff', '\uffff')
            for (ch in inputs) {
                println(ch.isJavaIdentifierStart())
                if (ch.isJavaIdentifierStart() != JCharacter.isJavaIdentifierStart(ch.code)) {
                    println("mismatch " + ch.code)
                }
            }
            println(JCharacter.isJavaIdentifierStart(0x10400))
            println(JCharacter.isJavaIdentifierStart(0x1f600))
        }
        """#
        try assertKotlinOutput(
            source,
            moduleName: "CharJavaIdentifierStart",
            expected: """
            true
            true
            false
            true
            true
            true
            true
            true
            true
            false
            false
            false
            false
            false
            false
            false
            false
            true
            false
            """ + "\n",
            allowDefaultStdlibLibrary: useArtifact,
            prepareTestStdlibCache: useArtifact
        )
    }

    @Test
    func testCharJavaIdentifierStartBindsBundledKotlin() throws {
        let ctx = try semaContext(
            from: "fun classify(c: Char): Boolean = c.isJavaIdentifierStart()",
            includeStdlib: true
        )
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let userFiles = Set(ctx.options.inputs)
        let call = try #require(ast.arena.exprs.indices.first { index in
            guard case let .memberCall(_, name, _, _, range) = ast.arena.exprs[index],
                  userFiles.contains(ctx.sourceManager.path(of: range.start.file))
            else { return false }
            return ctx.interner.resolve(name) == "isJavaIdentifierStart"
        })
        let binding = try #require(sema.bindings.callBinding(for: ExprID(rawValue: Int32(call))))
        #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        #expect(sema.symbols.externalLinkName(for: binding.chosenCallee) == nil)
    }
}
#endif
