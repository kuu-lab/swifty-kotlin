#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func experimentalUuidApiConstructorMatchesRuntimeParity(mode: EmitMode) throws {
        try withWorkspace { root in
            try runRuntimeParity("""
            import kotlin.uuid.ExperimentalUuidApi

            fun main() {
                val marker = ExperimentalUuidApi()
                println(marker is Annotation)
            }
            """, expected: "true\n", mode: mode, root: root)
        }
    }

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
#endif
