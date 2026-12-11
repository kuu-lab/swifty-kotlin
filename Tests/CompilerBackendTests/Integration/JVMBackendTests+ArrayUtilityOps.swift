#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func arrayUtilitiesRunAgainstRepositoryStdlib(mode: EmitMode) throws {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let fixture = repository.appendingPathComponent("Tests/SharedFixtures/Kotlin/array_utility_ops.kt")
        let expected = try String(
            contentsOf: repository.appendingPathComponent("Tests/SharedFixtures/Kotlin/array_utility_ops.expected"),
            encoding: .utf8
        )
        let source = try String(contentsOf: fixture, encoding: .utf8)

        try withWorkspace { root in
            let implementation = repository.appendingPathComponent("Sources/CompilerCore/Stdlib/jvm/kotlin/collections/ArrayUtilities.kt")
            let implementationJar = root.appendingPathComponent("array-utilities.jar")
            // Put the repository facade before kotlin-stdlib so execution uses this implementation.
            _ = try jvmTool("kotlinc", ["-nowarn", "-Xallow-kotlin-package", implementation.path, "-d", implementationJar.path], root: root)

            let runtime = try m11Runtime()
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: mode, runtimeClasspath: [implementationJar.path] + runtime.components(separatedBy: ":"), useJarLauncher: false)
        }
    }
}
#endif
