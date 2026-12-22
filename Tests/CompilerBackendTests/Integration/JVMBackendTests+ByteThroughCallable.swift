#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func byteBufferGetUuidNoArgumentExtensionMatchesOfficialRuntime() throws {
        let mode: EmitMode = .jvmClass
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
                mode: .jvmClass,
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
    @Test
    func nonReifiedCallableReferenceAdapters() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("nonReifiedCallableReferenceAdapters.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("nonReifiedCallableReferenceAdapters.out"), encoding: .utf8)
        try withWorkspace { root in
            try runM11(source, expected: expected, mode: .jvmClass, root: root)
        }
        try repositoryStdlibRuntimeRegression(name: "nonReifiedCallableReferenceAdapters")
    }
}
#endif
