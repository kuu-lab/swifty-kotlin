@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test(arguments: [false, true], [0, 2])
    func testAnnotatedObjectLiteralPropertyAcrossStdlibSurfaces(
        useArtifact: Bool,
        optimization: Int
    ) throws {
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        let artifact = useArtifact ? try Self.buildStdlibArtifact() : nil
        let source = try diffCaseSource("annotated_object_literal_property.kt", file: #filePath)

        try assertKotlinExecutableOutput(
            source,
            moduleName: "KUU2198AnnotatedObjectLiteralProperty",
            expected: "0\n1\n2\n3\n4\n",
            expectEmptyStderr: true,
            optLevel: optLevel,
            stdlibLibraryPath: artifact,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }
}
