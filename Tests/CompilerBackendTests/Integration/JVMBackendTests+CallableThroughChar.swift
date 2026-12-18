#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func callableReferenceCallByAllowsInapplicableMemberExtensions(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("callableReferenceCallByExtensionContracts.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("callableReferenceCallByExtensionContracts.out"), encoding: .utf8)
        try withWorkspace { root in
            try runM11(source, expected: expected, mode: mode, root: root)
        }
    }
}

extension JVMBackendTests {
    @Test
    func annotatedCatchParameterPreservesExceptionBinding() throws {
        try withWorkspace { root in
            try runM11("""
            fun main() {
                try {
                    error("caught")
                } catch (@Suppress("SwallowedException") exception: IllegalStateException) {
                    println(exception.message)
                }
            }
            """, expected: "caught\n", mode: .jvmJar, root: root)
        }
    }
}

extension JVMBackendTests {
    // KUU-4702..4707: the JVM consumer contracts declared only MIN/MAX_VALUE
    // and SIZE_* on Char.Companion, so the surrogate constants were unresolved.
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func ownStdlibCharCompanionSurrogateConstants(mode: EmitMode) throws {
        let library = try ownStdlibLibrary()
        try assertJVMOutput(
            """
        fun main() {
            println(Char.MAX_HIGH_SURROGATE.code)
            println(Char.MAX_LOW_SURROGATE.code)
            println(Char.MAX_SURROGATE.code)
            println(Char.MAX_VALUE.code)
            println(Char.MIN_HIGH_SURROGATE.code)
            println(Char.MIN_LOW_SURROGATE.code)
            println(Char.MIN_SURROGATE.code)
            println(Char.MIN_VALUE.code)
            println(Char.SIZE_BITS)
            println(Char.SIZE_BYTES)
            val high: Char = Char.Companion.MIN_HIGH_SURROGATE
            println(high == Char.MIN_SURROGATE)
        }
        """,
            expected: "56319\n57343\n57343\n65535\n55296\n56320\n55296\n0\n16\n2\ntrue\n",
            mode: mode,
            classpath: [library.path],
            useJarLauncher: false
        )
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func kuu4661CharIsDefinedResolvesAndMatchesRuntimeParity(mode: EmitMode) throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = #"""
            fun main() {
                println('A'.isDefined())
                println('\u0378'.isDefined())
                println('\uD800'.isDefined())
            }
            """#
            try runRuntimeParity(source, expected: "true\nfalse\ntrue\n", mode: mode, root: root)

            let javaSource = """
            public class JavaCharDefinedConsumer {
                public static void main(String[] args) {
                    System.out.println(kotlin.text.CharsKt.isDefined('A'));
                    System.out.println(kotlin.text.CharsKt.isDefined((char) 0x0378));
                    System.out.println(kotlin.text.CharsKt.isDefined((char) 0xD800));
                }
            }
            """
            try javaSource.write(to: root.appendingPathComponent("JavaCharDefinedConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["--release", "8", "-cp", library.path, "JavaCharDefinedConsumer.java"], root: root)
            let javaExecution = try java(["-cp", root.path + ":" + library.path, "JavaCharDefinedConsumer"])
            #expect(javaExecution.stdout == "true\nfalse\ntrue\n")
            #expect(javaExecution.stderr.isEmpty)
        }
    }
}
#endif
