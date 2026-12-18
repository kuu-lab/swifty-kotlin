#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func createCoroutineDefersInvocationAndCanOnlyResumeOnce() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
                import kotlin.coroutines.*

                fun main() {
                    val completion = object : Continuation<String> {
                        override val context: CoroutineContext get() = EmptyCoroutineContext
                        override fun resumeWith(result: Result<String>) {
                            println(result.getOrThrow())
                        }
                    }
                    val scoped: suspend String.() -> String = { this + "!" }
                    val coroutine = scoped.createCoroutine("receiver", completion)
                    println("created")
                    coroutine.resume(Unit)
                    try {
                        coroutine.resume(Unit)
                        println("resumed twice")
                    } catch (failure: IllegalStateException) {
                        println("already resumed")
                    }
                    val plain: suspend () -> String = { "plain" }
                    plain.createCoroutine(completion).resume(Unit)
                }
                """
            let (app, exit, diagnostics) = try m22Build(root: root, sources: [("Main.kt", source)], name: "app.jar", classpath: [stdlib.path])
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            _ = try jvmTool("kotlinc", ["Main.kt", "-d", "precompiled.jar"], root: root)
            for consumer in [app, root.appendingPathComponent("precompiled.jar")] {
                let run = try java(["-Xverify:all", "-cp", consumer.path + ":" + stdlib.path, "MainKt"])
                #expect(run.stdout == "created\nreceiver!\nalready resumed\nplain\n")
                #expect(run.stderr.isEmpty)
            }
        }
    }
}

extension JVMBackendTests {
    /// KUU-4649: `Charset.defaultCharset()` must resolve against the JVM JDK
    /// platform declaration of `java.nio.charset.Charset`, not only `forName`.
    @Test
    func charsetDefaultCharsetResolvesAndRunsOnJvm() throws {
        let source = """
        import java.nio.charset.Charset

        fun main() {
            println(Charset.defaultCharset().name())
            val charset: Charset = Charset.defaultCharset()
            println(charset.name() == Charset.forName("UTF-8").name())
        }
        """
        try assertJVMOutput(source, expected: "UTF-8\ntrue\n", moduleName: "M22", inputName: "Main.kt", mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Dfile.encoding=UTF-8", "-Xverify:all"])
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func defaultedVarargCallableReferencesEvaluateDefaultsAtInvocation(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("defaultedVarargCallableReferenceAdapters.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("defaultedVarargCallableReferenceAdapters.out"), encoding: .utf8)
        try withWorkspace { root in
            try runM11(source, expected: expected, mode: mode, root: root)
        }
        try repositoryStdlibRuntimeRegression(name: "defaultedVarargCallableReferenceAdapters", mode: mode)
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func deferredLocalsRejectInvalidInitializationBeforeReplacingOutput(mode: EmitMode) throws {
        let cases = [
            "fun main() { var value: Int; println(value) }",
            "fun main() { val value: Int; value = 1; value = 2 }",
            "fun read(flag: Boolean) { val value: Int; if (flag) value = 1; println(value) }",
            "fun read(flag: Boolean) { var value: Int; while (flag) { value = 1 }; println(value) }",
            "fun main() { var value: Int; value += 1 }",
            "fun main() { val value: Int; val initialize = { value = 1 }; initialize(); println(value) }",
        ]
        try withWorkspace { root in
            let output = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            if mode == .jvmClass { try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true) }
            let marker = mode == .jvmJar ? output : output.appendingPathComponent("marker")
            let original = Data("previous output".utf8)
            try original.write(to: marker)
            for source in cases {
                let result = try compile(source, root: root, mode: mode)
                #expect(result.0 != 0)
                #expect(result.1.contains { $0.severity == .error && $0.code.hasPrefix("KSWIFTK-SEMA") })
                #expect(!result.1.contains { $0.code.hasPrefix("KSWIFTK-ICE") })
                #expect(try Data(contentsOf: marker) == original)
                if mode == .jvmClass { #expect(try FileManager.default.contentsOfDirectory(atPath: output.path) == ["marker"]) }
            }
        }
    }
}
#endif
