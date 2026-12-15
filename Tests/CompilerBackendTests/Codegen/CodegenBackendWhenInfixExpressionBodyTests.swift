#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendWhenInfixExpressionBodyTests {
    @Test(arguments: [0, 2], [false, true])
    func whenToPairAndFollowingDeclarations(optimization: Int, stdlibFromSource: Bool) throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0 ..< 4 { root.deleteLastPathComponent() }
        let source = try String(contentsOf: root.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/when_expression_body_infix_to.kt"
        ), encoding: .utf8)
        let artifact = stdlibFromSource ? nil : try testStdlibArtifactPath()
        try assertKotlinExecutableOutput(
            source,
            moduleName: "WhenInfixExpressionBody",
            expected: "(1, 3)\n(1, 3)\n(2, 3)\n(1, 3)\n(2, 3)\n(1, 3)\n(2, 3)\n4\n5\n6\n",
            expectEmptyStderr: true,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            stdlibLibraryPath: artifact,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }
}
#endif
