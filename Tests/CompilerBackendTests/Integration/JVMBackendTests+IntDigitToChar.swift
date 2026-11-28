#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func intDigitToCharExecutesWithKotlinRuntime() throws {
        let runtime = try m11Runtime()
        let runtimeJars = runtime.split(separator: ":").map(String.init)
        let source = """
        fun main() {
            println(7.digitToChar())
            println(10.digitToChar(16))
            println(35.digitToChar(36))
        }
        """

        try withWorkspace { root in
            let bundledResult = try compile(source, root: root, mode: .jvmJar, includeJVMRuntime: true)
            try #require(bundledResult.0 == 0, "\(bundledResult.1.map(\.message))")
            let jar = root.appendingPathComponent("hello.jar").path
            let bundledExecution = try java(["-jar", jar])
            #expect(bundledExecution.exitCode == 0)
            #expect(bundledExecution.stdout == "7\nA\nZ\n")
            #expect(bundledExecution.stderr.isEmpty)

            let externalRuntimeResult = try compile(source, root: root, mode: .jvmJar, classpath: runtimeJars)
            try #require(externalRuntimeResult.0 == 0, "\(externalRuntimeResult.1.map(\.message))")
            let externalRuntimeExecution = try java(["-cp", jar + ":" + runtime, "HelloKt"])
            #expect(externalRuntimeExecution.exitCode == 0)
            #expect(externalRuntimeExecution.stdout == bundledExecution.stdout)
            #expect(externalRuntimeExecution.stderr.isEmpty)

            let referenceBuild = try jvmTool("kotlinc", ["hello.kt", "-include-runtime", "-d", "reference.jar"], root: root)
            try #require(referenceBuild.exitCode == 0, "\(referenceBuild.stderr)")
            let reference = try java(["-jar", root.appendingPathComponent("reference.jar").path])
            #expect(reference.exitCode == 0)
            #expect(reference.stdout == bundledExecution.stdout)
            #expect(reference.stderr.isEmpty)
        }
    }
}
#endif
