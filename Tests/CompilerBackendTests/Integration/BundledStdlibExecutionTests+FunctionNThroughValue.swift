import Foundation
import TestStdlibCache
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func testFunctionNNominalTypesCompileAndRun(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            class Increment : Function1<Int, Int> {
                override fun invoke(value: Int): Int = value + 1
            }

            class Constant : Function0<Int> {
                override fun invoke(): Int = 42
                fun callSelf(): Int = this()
            }

            fun main() {
                val simple: Function1<Int, Int> = { it + 1 }
                val qualified: kotlin.Function1<Int, Int> = simple
                val implementation: Function1<Int, Int> = Increment()
                println(simple(1))
                println(qualified(2))
                println(implementation(3))
                println(Constant().callSelf())
            }
            """,
            expectedOutput: "2\n3\n4\n42\n",
            moduleName: "KUU3580FunctionNNominalTypes",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }

    @Test
    func testFunctionNNominalTypesBeyond22CompileAndRun() throws {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: repository.appendingPathComponent(
                "Tests/SharedFixtures/Kotlin/kuu_3578_functionn_over_22.kt"
            ),
            encoding: .utf8
        )

        try compileAndRunKotlin(
            source,
            expectedOutput: "true\nfalse\nfalse\nOK\n",
            moduleName: "KUU3578FunctionNNominalTypesBeyond22",
            allowDefaultStdlibLibrary: false
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func testFunctionValueToStringMatchesReflectiveFunctionType(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        try compileAndRunKotlin(
            """
            fun check(expected: String, obj: Any?) {
                val actual = obj.toString()
                if (actual != expected) throw AssertionError("Expected: $expected, actual: $actual")
            }

            fun foo() = Unit

            fun capturedFunction(value: Int): () -> Int = { value }

            fun <T> genericFunctionDescription(): String = { value: T -> value }.toString()

            fun main() {
                check("() -> kotlin.Unit", {})
                check("() -> kotlin.Int", { 42 })
                check("() -> kotlin.Int", capturedFunction(42))
                check("(kotlin.Int, kotlin.Int) -> kotlin.Unit", { _: Int, _: Int -> })
                check("kotlin.Int.() -> kotlin.Unit", fun Int.() {})
                check("fun foo(): kotlin.Unit", ::foo)
                check("(T) -> T", genericFunctionDescription<String>())
                println("OK")
            }
            """,
            expectedOutput: "OK\n",
            moduleName: "KUU3581FunctionValueToString",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}
