@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func builtinStringConstructorReflection(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            import kotlin.reflect.full.*
            import kotlin.reflect.KProperty1
            fun main() {
                val constructors = String::class.constructors
                println(constructors.size)
                println(constructors.single().call().isEmpty())
                println(String::class.primaryConstructor == null)
                println(Int::class.memberProperties.isEmpty())
                val functions = String::class.memberFunctions
                val properties = String::class.memberProperties
                println(functions.any { it.name == "get" })
                println(properties.any { it.name == "length" })
                val get = functions.first { it.name == "get" }
                println(get.call("abc", 1) == 'b')
                println(get.returnType.classifier == Char::class)
                println(get.parameters.first().type.classifier == String::class)
                println(properties.first { it.name == "length" }.call("abc") == 3)
                @Suppress("UNCHECKED_CAST")
                val length = properties.first { it.name == "length" } as KProperty1<String, *>
                println(length.get("abc") == 3)
            }
            """,
            expectedOutput: "1\ntrue\nfalse\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\n",
            moduleName: "BuiltinStringConstructorReflection",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testByteStringIndexOfDefaultBridgesDispatch() throws {
        try compileAndRunKotlin(
            try diffCaseSource("kotlinx_io_bytestring_indexof_default_bridges.kt", file: #filePath),
            expectedOutput: "1\n2\n1\n-1\n-1\n0\n0\n",
            moduleName: "KUU2618ByteStringIndexOfDefaultBridges",
            allowDefaultStdlibLibrary: false
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func callableReferenceArgumentsCrossBoxedReceiverBoundary(fromSource: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let level = try #require(OptimizationLevel(rawValue: optimization))
        try compileAndRunKotlin(
            try diffCaseSource("callable_reference_argument_boxing.kt", file: #filePath),
            expectedOutput: "true\nfalse\nA\n1.5\n2.5\ntrue\ntrue\nnull\n-0.0\n-0.0\n-0.0\n-0.0\n",
            moduleName: "CallableReferenceArgumentBoxing",
            allowDefaultStdlibLibrary: !fromSource,
            optLevel: level
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func boundMemberFunctionReferenceWithTemporaryReceiverLinks(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        try compileAndRunKotlin(
            """
            class C { fun t() = 1 }
            fun main() {
                val r = C()::t
                println(r())
            }
            """,
            expectedOutput: "1\n",
            moduleName: "KUU2078BoundMemberFunctionReference",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }

    @Test(arguments: [true, false])
    func capturedExtensionFunctionReferenceMaterializesWithItsTargetName(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        try compileAndRunKotlin(
            """
            fun String.tag(): String = "ext:$this"

            fun main() {
                val ref = with("s") { ::tag }
                println(ref.name)
                println(ref.call())
            }
            """,
            expectedOutput: "tag\next:s\n",
            moduleName: "KUU1433CallableReference",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}
