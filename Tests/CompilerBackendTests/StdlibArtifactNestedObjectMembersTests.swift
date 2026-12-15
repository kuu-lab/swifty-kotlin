@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct StdlibArtifactNestedObjectMembersTests {
    @Test(arguments: [false, true])
    func testMainThreadFinalizerProcessorMembers(useArtifact: Bool) throws {
        let artifactPath = useArtifact ? try testStdlibArtifactPath() : nil
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let fixture = "stdlib_kotlin_native_runtime_GC_MainThreadFinalizerProcessor_MainThreadFinalizerProcessor_n"
        let fixtureDirectory = repoRoot.appendingPathComponent("Tests/SharedFixtures/Kotlin")
        let source = try String(
            contentsOf: fixtureDirectory.appendingPathComponent("\(fixture).kt"),
            encoding: .utf8
        )
        let expected = try String(
            contentsOf: fixtureDirectory.appendingPathComponent("\(fixture).expected.stdout"),
            encoding: .utf8
        )

        try assertKotlinExecutableOutput(
            source,
            moduleName: "KUU1578NestedObjectMemberReads",
            expected: expected,
            includeStdlib: !useArtifact,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false
        )
    }
}
