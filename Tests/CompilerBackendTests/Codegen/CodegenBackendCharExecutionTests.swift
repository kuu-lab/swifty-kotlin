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

    @Test(arguments: [false, true])
    func testCodegenCharIsISOControlBoundaries(useArtifact: Bool) throws {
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
            allowDefaultStdlibLibrary: useArtifact,
            prepareTestStdlibCache: useArtifact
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

    @Test
    func testCodegenCharPlusInt() throws {
        let source = """
        fun main() {
            println(('a' + 1).code)
            println(('A' + 25).code)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CharPlusIntExecution",
            expected:
                """
                98
                90
                """
                + "\n"
        )
    }

    @Test
    func testCodegenCharMinusInt() throws {
        let source = """
        fun main() {
            println(('b' - 1).code)
            println(('z' - 25).code)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CharMinusIntExecution",
            expected:
                """
                97
                97
                """
                + "\n"
        )
    }

    @Test
    func testCodegenCharMinusChar() throws {
        let source = """
        fun main() {
            println('b' - 'a')
            println('a' - 'b')
            println('z' - 'a')
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CharMinusCharExecution",
            expected:
                """
                1
                -1
                25
                """
                + "\n"
        )
    }

    @Test
    func testCodegenStringGetByIndex() throws {
        let source = """
        fun main() {
            println("hello"[1].code)
            println("world"[0].code)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "StringGetIndexExecution",
            expected:
                """
                101
                119
                """
                + "\n"
        )
    }

    @Test
    func testCodegenCharRangeForEachAscending() throws {
        let source = """
        fun main() {
            ('a'..'e').forEach { c -> println(c.code) }
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CharRangeForEachAscending",
            expected:
                """
                97
                98
                99
                100
                101
                """
                + "\n"
        )
    }

    @Test
    func testCodegenCharRangeForEachEmpty() throws {
        let source = """
        fun main() {
            ('e'..'a').forEach { c -> println(c.code) }
            println("done")
        }
        """

        try assertKotlinOutput(source, moduleName: "CharRangeForEachEmpty", expected: "done\n")
    }

    @Test
    func testCodegenCharProgressionForEachDescending() throws {
        let source = """
        fun main() {
            ('e' downTo 'a').forEach { c -> println(c.code) }
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CharProgressionForEachDescending",
            expected:
                """
                101
                100
                99
                98
                97
                """
                + "\n"
        )
    }

    @Test
    func testCodegenCharIsJavaIdentifierPartTypicalValues() throws {
        let source = """
        fun main() {
            println('A'.isJavaIdentifierPart())
            println('5'.isJavaIdentifierPart())
            println('_'.isJavaIdentifierPart())
            println('$'.isJavaIdentifierPart())
            println(' '.isJavaIdentifierPart())
            println('+'.isJavaIdentifierPart())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CharIsJavaIdentifierPartTypical",
            expected:
                """
                true
                true
                true
                true
                false
                false
                """
                + "\n"
        )
    }

    @Test
    func testCodegenCharIsJavaIdentifierPartDigitAllowedButStartForbids() throws {
        let source = """
        fun main() {
            println('5'.isJavaIdentifierPart())
            println('5'.isJavaIdentifierStart())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CharIsJavaIdentifierPartVsStart",
            expected:
                """
                true
                false
                """
                + "\n"
        )
    }

    @Test
    func testCodegenForLoopStringIterationMemberCall() throws {
        let source = """
        fun main() {
            for (ch in "abc") {
                println(ch.digitToIntOrNull(16))
            }
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ForLoopStringIterationMemberCall",
            expected:
                """
                10
                11
                12
                """
                + "\n"
        )
    }

    @Test
    func testCodegenForLoopStringIterationExplicitCharType() throws {
        let source = """
        fun main() {
            for (ch in "abc") {
                val x: Char = ch
                println(x.digitToIntOrNull(16))
            }
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ForLoopStringIterationExplicitCharType",
            expected:
                """
                10
                11
                12
                """
                + "\n"
        )
    }

    @Test
    func testCodegenForLoopUntilRangeIndexedStringCharMemberCall() throws {
        let source = """
        fun main() {
            val hex = "abc"
            for (i in 0 until hex.length) {
                val ch = hex[i]
                println(ch.digitToIntOrNull(16))
            }
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ForLoopUntilRangeIndexedStringCharMemberCall",
            expected:
                """
                10
                11
                12
                """
                + "\n"
        )
    }

    @Test
    func testCodegenForLoopUntilRangeExplicitIntType() throws {
        let source = """
        fun main() {
            for (i in 0 until 3) {
                val x: Int = i
                println(x)
            }
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ForLoopUntilRangeExplicitIntType",
            expected:
                """
                0
                1
                2
                """
                + "\n"
        )
    }

    @Test
    func testCodegenForLoopCharRangeExplicitCharType() throws {
        let source = """
        fun main() {
            for (c in 'a'..'e') {
                val x: Char = c
                println(x.code)
            }
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ForLoopCharRangeExplicitCharType",
            expected:
                """
                97
                98
                99
                100
                101
                """
                + "\n"
        )
    }
}
#endif
