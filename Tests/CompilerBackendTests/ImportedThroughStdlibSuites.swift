#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct ImportedDefaultArgumentInheritanceTests {
    @Test func overrideWithoutDefaultsResolvesBaseStubViaLibrary() throws {
        try withCompiledLibrary(
            source: """
            package inheriteddefaults
            interface Formatter {
                fun format(value: Int, suffix: String = "!"): String
            }
            class Bang : Formatter {
                override fun format(value: Int, suffix: String): String = "$value$suffix"
            }
            """,
            moduleName: "InheritedDefaultsLib"
        ) { libraryPath in
            try withTemporaryFile(contents: """
            import inheriteddefaults.Bang
            fun main() {
                println(Bang().format(7))
                println(Bang().format(8, "?"))
            }
            """) { path in
                let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
                defer { try? FileManager.default.removeItem(atPath: output) }
                let context = makeCompilationContext(
                    inputs: [path], emit: .executable, outputPath: output, searchPaths: [libraryPath], includeStdlib: true
                )
                try runToLowering(context)
                #expect(!context.diagnostics.hasError, "unexpected diagnostics: \(context.diagnostics.diagnostics)")
                try CodegenPhase().run(context)
                try LinkPhase().run(context)
                let result = try CommandRunner.run(executable: output, arguments: [])
                #expect(result.exitCode == 0)
                #expect(result.stdout == "7!\n8?\n")
            }
        }
    }
}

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
#endif
