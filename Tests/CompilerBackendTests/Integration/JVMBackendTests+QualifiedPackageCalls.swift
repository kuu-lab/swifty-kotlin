#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func qualifiedPackageFunctionsUseOrdinaryDirectCalls(mode: EmitMode) throws {
        try assertJVMOutput(
            """
            import fixture.echo as aliasEcho

            class LocalIO {
                fun println(value: String) { print("member:"); print(value); println() }
            }
            class LocalNamespace { val io = LocalIO() }
            fun mark(label: String, value: Int): Int { println(label); return value }
            fun apply(function: (Int) -> Int): Int = function(3)
            fun main() {
                kotlin.io.println("qualified")
                kotlin.io.print("print:")
                println(fixture.echo("source"))
                println(aliasEcho("alias"))
                println(fixture.sum(mark("first", 2), mark("second", 3)))
                println(apply { it + 1 })
                val kotlin = LocalNamespace()
                kotlin.io.println("shadow")
            }
            """,
            expected: "qualified\nprint:source\nalias\nfirst\nsecond\n5\n4\nmember:shadow\n",
            mode: mode,
            additionalSources: [("Library.kt", """
                package fixture
                fun echo(value: String): String = value
                fun sum(first: Int, second: Int): Int = first + second
                """)]
        )
    }

    @Test
    func unresolvedValueReceiverIsNotTreatedAsPackageQualifier() throws {
        try assertJVMDiagnostics(
            "fun main() { missingReceiver.println(\"invalid\") }",
            expectedExitCode: 1, forbidICE: true, outputShouldBeAbsent: true
        )
    }
}
#endif
