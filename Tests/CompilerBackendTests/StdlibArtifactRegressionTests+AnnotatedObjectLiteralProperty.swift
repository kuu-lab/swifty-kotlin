@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testAnnotatedObjectLiteralPropertyAcrossStdlibSurfaces() throws {
        let optLevel = try #require(OptimizationLevel(rawValue: 0))
        let artifact = try Self.buildStdlibArtifact()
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
