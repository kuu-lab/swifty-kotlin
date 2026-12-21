#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendCharExecutionTests {

    @Test
    func testNullableCharCodeUnboxesTheReceiverAndBoxesTheIntResult() throws {
        try assertKotlinOutput(
            """
            fun code(value: Char?): Int? = value?.code
            fun main() {
                val value: Char? = 'a'
                val erased: Any? = value?.code
                println(erased is Int)
                println(erased)
                println(code('\\u0000'))
                println(code('\\uD83D'))
                println(code('\\uDE00'))
                println(code('\\uFFFF'))
                println(code(null))
                println(value?.code == 97)
            }
            """,
            moduleName: "NullableCharCode",
            expected: "true\n97\n0\n55357\n56832\n65535\nnull\ntrue\n"
        )
    }

    @Test
    func testCharCodePropertyAndSameNamedExtensionRemainDistinct() throws {
        try assertKotlinOutput(
            """
            fun Char.code(): Int = this.code + 10
            fun Char.implicitCode(): Int = code

            fun main() {
                val present: Char? = 'b'
                val absent: Char? = null
                println('a'.code)
                println('a'.code())
                println('a'.implicitCode())
                println(present?.code)
                println(present?.code())
                println(absent?.code)
                println(absent?.code())
            }
            """,
            moduleName: "CharCodePropertyAndExtension",
            expected: "97\n107\n97\n98\n108\nnull\nnull\n"
        )
    }

    @Test
    func testCodegenCharIsISOControlBoundaries() throws {
        let source = """
        fun classify(c: Char): Boolean = c.isISOControl()

        fun main() {
            println(classify('\\u0000'))
            println(classify('\\u001f'))
            println(classify(' '))
            println(classify('\\u007e'))
            println(classify('\\u007f'))
            println(classify('\\u009f'))
            println(classify('\\u00a0'))
            println(classify('\\ud800'))
            println(classify('\\uffff'))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CharIsISOControlExecution",
            expected: "true\ntrue\nfalse\nfalse\ntrue\ntrue\nfalse\nfalse\nfalse\n",
            allowDefaultStdlibLibrary: true,
            prepareTestStdlibCache: true
        )
    }

    @Test
    func testCharISOControlBindsBundledKotlin() throws {
        let ctx = try semaContext(
            from: "fun classify(c: Char): Boolean = c.isISOControl()",
            includeStdlib: true
        )
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let userFiles = Set(ctx.options.inputs)
        let call = try #require(ast.arena.exprs.indices.first { index in
            guard case let .memberCall(_, name, _, _, range) = ast.arena.exprs[index],
                  userFiles.contains(ctx.sourceManager.path(of: range.start.file))
            else { return false }
            return ctx.interner.resolve(name) == "isISOControl"
        })
        let binding = try #require(sema.bindings.callBinding(for: ExprID(rawValue: Int32(call))))
        #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        #expect(sema.symbols.externalLinkName(for: binding.chosenCallee) == nil)
    }
}
#endif
