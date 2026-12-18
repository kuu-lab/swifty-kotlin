#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func namedContextParametersCompileResolveAndRunOnJvm() throws {
        try withWorkspace { root in
            try runM11(
                """
                context(prefix: String)
                fun greet(): String = prefix + "!"
                fun main() { println(with("hello") { greet() }) }
                """,
                expected: "hello!\n",
                mode: .jvmJar,
                root: root
            )

            let missingContext = try compile(
                """
                context(prefix: String)
                fun greet(): String = prefix + "!"
                fun main() { println(greet()) }
                """,
                root: root,
                mode: .jvmJar
            )
            #expect(missingContext.0 != 0)
            #expect(missingContext.1.contains {
                $0.severity == .error && $0.code.hasPrefix("KSWIFTK-SEMA-")
            }, "\(missingContext.1.map(\.message))")
            #expect(!missingContext.1.contains { $0.code == "KSWIFTK-JVM-0001" })

            try runM11(
                """
                fun greet(prefix: String): String = prefix + "!"
                fun main() { println(greet("hello")) }
                """,
                expected: "hello!\n",
                mode: .jvmJar,
                root: root
            )
        }
    }
}

extension JVMBackendTests {
    @Test
    func precompiledNaturalOrderUsesPublicComparisonsFacade() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                val comparator = naturalOrder<String>()
                println(comparator.compare("a", "b") < 0)
                println(comparator.compare("b", "a") > 0)
                println(comparator.compare("a", "a"))
                val by = compareBy<String>({ it.length }, { it })
                println(by.compare("b", "a") > 0)
                println(by.compare("z", "aa") < 0)
            }
            """
            try source.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["Probe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let bytecode = try javap(["-c", "-cp", app.path, "ProbeKt"])
            #expect(bytecode.stdout.contains("kotlin/comparisons/ComparisonsKt.naturalOrder"))
            #expect(bytecode.stdout.contains("kotlin/comparisons/ComparisonsKt.compareBy"))
            let candidate = try java(["-cp", app.path + ":" + stdlib.path, "ProbeKt"])
            #expect(candidate.stdout == "true\ntrue\n0\ntrue\ntrue\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func jvmInlineCallbackCanCallTheSameInlineFunctionAgain() throws {
        let library = try ownStdlibLibrary()
        let source = """
        fun main() {
            println("outer".also { outer ->
                "inner".also { println("$outer/$it") }
            })
        }
        """
        try assertJVMOutput(source, expected: "outer/inner\nouter\n", moduleName: "M22", inputName: "Main.kt", classpath: [library.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}
#endif
