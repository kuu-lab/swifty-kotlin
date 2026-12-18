#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func byteBufferGetUuidNoArgumentExtensionMatchesOfficialRuntime(mode: EmitMode) throws {
        try withWorkspace { root in
            let officialRuntime = try m11Runtime()
            let ownRuntime = try ownStdlibLibrary()
            let source = """
            @file:OptIn(kotlin.uuid.ExperimentalUuidApi::class)

            import kotlin.uuid.Uuid
            import kotlin.uuid.getUuid
            import kotlin.uuid.putUuid
            import java.nio.ByteBuffer

            fun main() {
                val original = Uuid.parse("550e8400-e29b-41d4-a716-446655440000")
                val buffer = ByteBuffer.allocate(16)
                buffer.putUuid(original)
                buffer.position(0)
                println(buffer.getUuid() == original)
                println(buffer.position())
            }
            """
            let compileResult = try compile(
                source,
                root: root,
                mode: mode,
                classpath: [ownRuntime.path] + officialRuntime.components(separatedBy: ":")
            )
            #expect(compileResult.0 == 0, "\(compileResult.1.map(\.message))")

            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let candidateClasspath = ([artifact, ownRuntime.path] + officialRuntime.components(separatedBy: ":"))
                .joined(separator: ":")
            let candidate = try java(["-cp", candidateClasspath, "HelloKt"])
            #expect(candidate.stdout == "true\n16\n")
            #expect(candidate.stderr.isEmpty)

            _ = try jvmTool("kotlinc", ["hello.kt", "-cp", officialRuntime, "-d", "reference.jar"], root: root)
            let reference = try java([
                "-cp",
                root.appendingPathComponent("reference.jar").path + ":" + officialRuntime,
                "HelloKt"
            ])
            #expect(reference.stdout == "true\n16\n")
            #expect(reference.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func callablePropertiesSeparateDispatchAndFunctionReceivers(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM4("""
            class Converter(private val action: Int.() -> String) {
                fun lexical(value: Int): String = value.action()
                fun explicit(value: Int): String = action.invoke(value)
                fun snapshot(value: Int): String { val callback = action; return callback(value) }
            }
            class Holder(val action: Int.() -> String)
            var reads = 0
            val tracked: String.(Int) -> String
                get() { reads += 1; return { n -> this + n.toString() } }
            inline fun inlineReceiver(value: Int, action: Int.() -> String): String = value.action()
            fun main() {
                val converter = Converter { "n=" + this.toString() }
                println(converter.lexical(7))
                println(converter.explicit(8))
                println(converter.snapshot(9))
                val holder = Holder { "h=" + this.toString() }
                println(holder.action(10))
                println(holder.action.invoke(11))
                println(inlineReceiver(12) { "i=" + this.toString() })
                val absent: String? = null
                println(absent?.tracked(1)); println(reads)
                println("x".tracked(2)); println(reads)
                val present: String? = "y"
                println(present?.tracked(3)); println(reads)
            }
            """, expected: "n=7\nn=8\nn=9\nh=10\nh=11\ni=12\nnull\n0\nx2\n1\ny3\n2\n", mode: mode, root: root)
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func nonReifiedCallableReferenceAdapters(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("nonReifiedCallableReferenceAdapters.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("nonReifiedCallableReferenceAdapters.out"), encoding: .utf8)
        try withWorkspace { root in
            try runM11(source, expected: expected, mode: mode, root: root)
        }
        try repositoryStdlibRuntimeRegression(name: "nonReifiedCallableReferenceAdapters", mode: mode)
    }
}
#endif
