@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test(arguments: [false, true])
    func testCollectionEqualityAcrossSourceAndFreshLibrary(useArtifact: Bool) throws {
        let artifactPath = useArtifact ? try Self.buildStdlibArtifact() : nil
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let fixture = repoRoot.appendingPathComponent("Tests/SharedFixtures/Kotlin/collection_equality.kt")
        try assertKotlinExecutableOutput(
            inputPath: fixture.path,
            moduleName: "CollectionEquality",
            expected: "OK\n",
            includeStdlib: !useArtifact,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            prepareTestStdlibCache: false,
            requireNoDiagnosticErrors: true
        )
    }

    @Test(arguments: [false, true])
    func testCollectionEqualityRequiresOptIn(useArtifact: Bool) throws {
        let artifactPath = useArtifact ? try Self.buildStdlibArtifact() : nil
        let source = """
        fun requiresStdlibOptIn() {
            listOf(1).allEqual()
            sequenceOf(1).allEqualBy { it }
            arrayOf(1).allDistinct()
            intArrayOf(1).allDistinctBy { it }
        }

        @OptIn(ExperimentalStdlibApi::class)
        fun requiresUnsignedOptIn(values: UIntArray) {
            values.allDistinct()
        }
        """
        try withTemporaryFile(contents: source) { path in
            let context = CompilerTestSupport.makeCompilationContext(
                inputs: [path],
                includeStdlib: !useArtifact,
                stdlibLibraryPath: artifactPath,
                allowDefaultStdlibLibrary: false
            )
            do {
                try runSema(context)
            } catch {
            }

            let diagnostics = context.diagnostics.diagnostics.filter {
                guard let range = $0.primaryRange else { return false }
                return isUserSourceRange(range, in: context)
            }
            let errors = diagnostics.filter { $0.severity == .error }
            #expect(errors.count == 4)
            #expect(errors.allSatisfy {
                $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.message.contains("ExperimentalStdlibApi")
            })
            #expect(diagnostics.contains {
                $0.severity == .warning && $0.code == "KSWIFTK-SEMA-OPT-IN"
                    && $0.message.contains("ExperimentalUnsignedTypes")
            })
        }
    }
}
