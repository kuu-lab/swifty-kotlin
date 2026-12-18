@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testObjectLiteralImplicitStringReceiverAcrossStdlibSurfaces() throws {
        let cases = [
            ("object_literal_implicit_string_receiver.kt", "65\n"),
            ("object_literal_nested_string_receiver.kt", "true\n65\n67\n66\n68\nfalse\n69\n70\n74\n72\n90\n75\n76\n1\n"),
        ]
        let artifactPath = try Self.buildStdlibArtifact()
        for (fileName, expected) in cases {
            let source = try diffCaseSource(fileName)
            for (_, libraryPath) in [("source", nil), ("artifact", artifactPath)] {
                for optLevel in [OptimizationLevel.O0, .O2] {
                    try assertKotlinExecutableOutput(
                        source,
                        moduleName: "ObjectLiteralStringReceiver",
                        expected: expected,
                        expectEmptyStderr: true,
                        optLevel: optLevel,
                        stdlibLibraryPath: libraryPath,
                        allowDefaultStdlibLibrary: false,
                        requireNoDiagnosticErrors: true
                    )
                }
            }
        }
    }
}
