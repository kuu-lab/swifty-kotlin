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
        let source = try diffCaseSource("annotated_object_literal_property.kt", file: #filePath)

        let result = try runStdlibArtifact(
            source: source,
            moduleName: "KUU2198AnnotatedObjectLiteralProperty",
            useArtifact: useArtifact,
            optLevel: optLevel
        )
        let surface = useArtifact ? "fresh .kklib" : "source"
        let route = "\(surface), O\(optimization)"
        #expect(result.exitCode == 0, "\(route): \(result.stderr)")
        #expect(result.stderr.isEmpty, "\(route): \(result.stderr)")
        #expect(result.stdout == "0\n1\n2\n3\n4\n", "\(route): \(String(reflecting: result.stdout))")
    }
}
