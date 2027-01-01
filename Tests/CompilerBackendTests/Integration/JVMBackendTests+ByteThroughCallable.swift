#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func byteBufferGetUuidNoArgumentExtensionMatchesOfficialRuntime() throws {
        try withWorkspace { root in
            // The UUID implementation lives in the official provider. Mixing
            // two stdlib archives can shadow its internal implementation classes.
            let officialRuntime = try m11Runtime()
            let classpath = officialRuntime.components(separatedBy: ":")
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
            for mode in [EmitMode.jvmClass, .jvmJar] {
                try assertJVMOutputInWorkspace(
                    source, root: root, expected: "true\n16\n", mode: mode,
                    classpath: classpath, useJarLauncher: false
                )
            }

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
    @Test
    func nonReifiedCallableReferenceAdapters() throws {
        try repositoryStdlibRuntimeRegression(name: "nonReifiedCallableReferenceAdapters")
    }
}
#endif
