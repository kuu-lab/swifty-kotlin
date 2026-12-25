#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func charNumericConversionsResolveOnJvmSurface() throws {
        let library = try ownStdlibRuntime()
        try withWorkspace { root in
            let source = """
            import kotlin.toShort as narrow
            import kotlin.toLong as widen
            import kotlin.coroutines.*

            suspend fun acceptSuspending(block: suspend (Char) -> Unit) {
                block(Char(65))
                println("suspend-adapter")
            }

            fun main() {
                val high = Char(0xD800)
                val max = Char(0xFFFF)
                println(high.toByte())
                println(high.toShort())
                println(high.toInt())
                println(high.toLong())
                println(high.code.toUInt())
                println(high.code.toULong())
                println(max.code)
                println(max.code.toUInt())
                println(max.code.toULong())

                val value = Char(65)
                println(value.narrow())
                println(value.widen())
                val toByte: () -> Byte = value::toByte
                val toShort: () -> Short = value::toShort
                val toLong: () -> Long = value::toLong
                println((toByte as kotlin.reflect.KFunction<*>).call())
                println(toShort())
                println((toShort as kotlin.reflect.KFunction<*>).call())
                println(toLong())
                println((toLong as kotlin.reflect.KFunction<*>).call())

                val unboundToShort: (Char) -> Short = Char::toShort
                println(unboundToShort(high))

                val discardByte: (Char) -> Unit = Char::toByte
                val discardShort: (Char) -> Unit = Char::toShort
                val discardLong: (Char) -> Unit = Char::toLong
                discardByte(high)
                discardShort(high)
                discardLong(high)
                val invokeSuspending: suspend () -> Unit = { acceptSuspending(Char::toLong) }
                invokeSuspending.startCoroutine(object: Continuation<Unit> {
                    override val context: CoroutineContext = EmptyCoroutineContext
                    override fun resumeWith(result: Result<Unit>) { result.getOrThrow() }
                })
            }
            """
            let app = try m22Build(
                root: root,
                sources: [("hello.kt", source)],
                name: "app.jar",
                mode: .jvmJar,
                classpath: [library.path]
            )
            try #require(app.1 == 0, "\(app.2.map(\.message))")
            let execution = try java(["-cp", app.0.path + ":" + library.path, "HelloKt"])
            #expect(execution.stdout == "0\n-10240\n55296\n55296\n55296\n55296\n65535\n65535\n65535\n65\n65\n65\n65\n65\n65\n65\n-10240\nsuspend-adapter\n")
            #expect(execution.stderr.isEmpty)
            for conversion in ["toByte", "toShort", "toLong"] {
                #expect(app.2.contains { diagnostic in
                    diagnostic.code == "KSWIFTK-SEMA-DEPRECATED"
                        && diagnostic.message.contains("'kotlin.\(conversion)'")
                })
            }

            let standaloneSource = """
            import kotlin.toByte as narrowByte
            import kotlin.toShort as narrowShort
            import kotlin.toLong as widen

            fun main() {
                val value = Char(0xD800)
                println(value.toByte())
                println(value.toShort())
                println(value.toLong())
                println(value.narrowByte())
                println(value.narrowShort())
                println(value.widen())
            }
            """
            let standalone = try m22Build(
                root: root,
                sources: [("standalone.kt", standaloneSource)],
                name: "standalone.jar",
                classpath: []
            )
            try #require(standalone.1 == 0, "\(standalone.2.map(\.message))")
            let standaloneExecution = try java(["-jar", standalone.0.path])
            #expect(standaloneExecution.exitCode == 0, "\(standaloneExecution.stderr)")
            #expect(standaloneExecution.stdout == "0\n-10240\n55296\n0\n-10240\n55296\n")
            #expect(standaloneExecution.stderr.isEmpty)

            // Compile the ordinary inline property contract without stock
            // Kotlin metadata on the classpath (including const/annotation
            // evaluation and its unbound property reference).
            let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
            let codeSource = try String(contentsOf: fixtures.appendingPathComponent("charCodeContracts.kt"), encoding: .utf8)
            let codeExpected = try String(contentsOf: fixtures.appendingPathComponent("charCodeContracts.out"), encoding: .utf8)
            let codeApp = try m22Build(root: root, sources: [("Code.kt", codeSource)], name: "code-own.jar", mode: .jvmJar, classpath: [library.path])
            try #require(codeApp.1 == 0, "\(codeApp.2.map(\.message))")
            let codeRun = try java(["-Xverify:all", "-cp", codeApp.0.path + ":" + library.path, "CodeKt"])
            #expect(codeRun.exitCode == 0, "\(codeRun.stderr)")
            #expect(codeRun.stdout == codeExpected)
            #expect(codeRun.stderr.isEmpty)
            try codeSource.write(to: root.appendingPathComponent("Code.kt"), atomically: true, encoding: .utf8)
            let official = root.appendingPathComponent("code-official.jar")
            let compiled = try jvmTool("kotlinc", ["Code.kt", "-no-stdlib", "-no-reflect", "-classpath", library.path, "-d", official.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let officialRun = try java(["-Xverify:all", "-cp", official.path + ":" + library.path, "CodeKt"])
            #expect(officialRun.exitCode == 0, "\(officialRun.stderr)")
            #expect(officialRun.stdout == codeExpected)
            #expect(officialRun.stderr.isEmpty)
        }
    }
}
#endif
