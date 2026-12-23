@testable import CompilerCore
import Foundation
#if canImport(Testing)
import Testing

@Suite
struct CodegenBackendCollectionSearchHOFRegressionTests {

    @Test
    func codegenPrivateNestedContainsInFold() throws {
        _ = try testStdlibArtifactPath()
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/private_nested_contains_fold.kt"
        ), encoding: .utf8)
        try assertKotlinOutput(
            source,
            moduleName: "PrivateNestedContainsFold",
            expected: "13\n13\n3\n4\n23\n",
            optLevel: .O0,
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func codegenArrayRequireNoNulls() throws {
        _ = try testStdlibArtifactPath()
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/array_require_no_nulls.kt"
        ), encoding: .utf8)
        try assertKotlinOutput(
            source,
            moduleName: "ArrayRequireNoNulls",
            expected: "[1, 2]\nnull rejected\n",
            allowDefaultStdlibLibrary: true
        )
    }

}
#endif
