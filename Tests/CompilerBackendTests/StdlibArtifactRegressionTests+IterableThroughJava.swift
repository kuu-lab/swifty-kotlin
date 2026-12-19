@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testIterableChunkedCopiesEachChunkAndReadsSourceOnce() throws {
        let source = try CompilerTestSupport.diffCaseSource("iterable_chunked_snapshot.kt", file: #filePath)
        let expected = try CompilerTestSupport.diffCaseSource("iterable_chunked_snapshot.expected", file: #filePath)
        let artifactPath = try Self.buildStdlibArtifact()
        for path in [nil, artifactPath] {
            try assertKotlinExecutableOutput(
                source,
                moduleName: "IterableChunkedSnapshot",
                expected: expected,
                expectEmptyStderr: true,
                includeStdlib: path == nil,
                stdlibLibraryPath: path,
                allowDefaultStdlibLibrary: false,
                prepareTestStdlibCache: false,
                requireNoDiagnosticErrors: true
            )
        }
    }
}

extension StdlibArtifactRegressionTests {
    @Test
    func testIterableZipWithNextPairsReadSourceOnceInOrder() throws {
        let source = try CompilerTestSupport.diffCaseSource("iterable_zip_with_next_pairs.kt", file: #filePath)
        let expected = try CompilerTestSupport.diffCaseSource("iterable_zip_with_next_pairs.expected", file: #filePath)
        let artifactPath = try Self.buildStdlibArtifact()
        for path in [nil, artifactPath] {
            try assertKotlinExecutableOutput(
                source,
                moduleName: "IterableZipWithNextPairs",
                expected: expected,
                expectEmptyStderr: true,
                includeStdlib: path == nil,
                stdlibLibraryPath: path,
                allowDefaultStdlibLibrary: false,
                prepareTestStdlibCache: false,
                requireNoDiagnosticErrors: true
            )
        }
    }
}

extension StdlibArtifactRegressionTests {
    @Test
    func testJavaCharacterUnicodeAcrossStdlibSurfaces() throws {
        let source = try diffCaseSource("java_character_unicode.kt", file: #filePath)
        let numericOutput = [6, 7, 16] + [1, 1, 1, 1, 1, 2, 2, 2, 2]
            + Array(0...16) + Array(18...30) + [19, 0, 0, 1, 2, 6, 16, 18, 0]
        let expected = (numericOutput.map(String.init)
            + Array(repeating: "true", count: 10) + Array(repeating: "false", count: 10)
            + ["true", "true", "true", "false", "true", "65", "0"]
            + [
                "true", "true", "true", "true", "true", "true", "false",
                "true", "true", "true", "A", "a", "65", "97", "A", "65",
                "9", "9", "-1", "-1", "9", "z", "true", "9", "10", "50",
                "-2", "-1", "true", "true", "false", "true", "true", "true",
                "2", "16", "6", "0", "65535",
                "55296", "56319", "56320", "57343", "55296", "57343",
                "true", "true", "true", "true",
                "2", "36", "65536", "0", "1114111",
            ])
            .joined(separator: "\n") + "\n"
        let artifactPath = try Self.buildStdlibArtifact()
        for (surface, libraryPath) in [("source", nil), ("artifact", artifactPath)] {
            do {
                let optLevel = TestOptimization.defaultLevel
                try assertKotlinExecutableOutput(
                    source,
                    moduleName: "KUU2039_\(surface)_\(optLevel.rawValue)",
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
