@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func jdkEnhancedMembersAcrossBundledSourceAndFreshKklib() throws {
        let declaration = """
        package kotlin.internal

        internal annotation class KsJdkEnhancedMember

        interface Enhanced {
            @KsJdkEnhancedMember
            fun update(value: Int) {}

            fun update(value: String) {}
            fun remove(key: String): Int? = null

            @KsJdkEnhancedMember
            fun remove(key: String, value: Int): Boolean = false
        }
        """
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = try buildJavaMemberArtifact(declaration, in: directory)
        let consumer = """
        import kotlin.internal.Enhanced

        interface Own : Enhanced {
            fun update(value: Int)
            fun update(value: String)
            fun remove(key: String): Int?
            fun remove(key: String, value: Int): Boolean
        }
        interface Explicit : Enhanced {
            override fun update(value: Int)
            override fun remove(key: String): Int?
            override fun remove(key: String, value: Int): Boolean
        }
        """

        _ = try semaContext(
            from: [declaration, consumer],
            expecting: [
                .error("KSWIFTK-SEMA-OVERRIDE", containing: "update", count: 2),
                .error("KSWIFTK-SEMA-OVERRIDE", containing: "remove", count: 2),
            ]
        )
        for (surface, library) in [("source", nil), ("fresh .kklib", artifact)] {
            try runJavaMemberSema(
                source: consumer, surface: surface, libraryPath: library,
                declaration: declaration, expectErrors: true
            ) { diagnostics in
                assertExpectedDiagnostics([
                    .error("KSWIFTK-SEMA-OVERRIDE", containing: "update"),
                    .error("KSWIFTK-SEMA-OVERRIDE", containing: "remove"),
                ], in: diagnostics.diagnostics)
            }
        }
    }

    @Test
    func testNonStableParameterNamesAcrossBundledSourceAndFreshKklib() throws {
        let declaration = """
        package kotlin.internal

        internal annotation class NonStableParameterNames

        public class JavaShape {
            @NonStableParameterNames
            public fun getChars(srcBegin: Int, srcEnd: Int, dst: Int, dstBegin: Int) {}

            public fun kotlinMethod(srcBegin: Int, srcEnd: Int, dst: Int, dstBegin: Int) {}
        }
        """
        let artifactDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: artifactDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: artifactDirectory) }
        let artifactPath = try buildJavaMemberArtifact(declaration, in: artifactDirectory)

        let acceptedCalls = """
        import kotlin.internal.JavaShape

        fun positionalJavaShapeCall() {
            JavaShape().getChars(0, 1, 2, 3)
        }

        fun namedKotlinCall() {
            JavaShape().kotlinMethod(srcBegin = 0, srcEnd = 1, dst = 2, dstBegin = 3)
        }
        """
        let rejectedCall = """
        import kotlin.internal.JavaShape

        fun namedJavaShapeCall() {
            JavaShape().getChars(srcBegin = 0, srcEnd = 1, dst = 2, dstBegin = 3)
        }
        """

        for (surface, libraryPath) in [("bundled source", nil), ("fresh .kklib", artifactPath)] {
            try runJavaMemberSema(
                source: acceptedCalls,
                surface: surface,
                libraryPath: libraryPath,
                declaration: declaration,
                expectErrors: false
            ) { diagnostics in
                #expect(
                    !diagnostics.hasError,
                    "Positional Java-shaped calls and Kotlin named calls should compile with \(surface): \(diagnostics.diagnostics)"
                )
            }
            try runJavaMemberSema(
                source: rejectedCall,
                surface: surface,
                libraryPath: libraryPath,
                declaration: declaration,
                expectErrors: true
            ) { diagnostics in
                #expect(
                    diagnostics.hasError,
                    "Named arguments to a Java-shaped declaration should be rejected with \(surface)"
                )
            }
        }
    }
}

private func buildJavaMemberArtifact(_ declaration: String, in directory: URL) throws -> String {
    var artifactPath: String?
    try withTemporaryFile(contents: declaration) { inputPath in
        let outputBase = directory.appendingPathComponent("KUU3634Stdlib").path
        let context = CompilationContext(
            options: CompilerOptions(
                moduleName: "KSwiftKStdlib",
                inputs: [inputPath],
                outputPath: outputBase,
                emit: .library,
                target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false,
                stdlibOnly: true,
                allowDefaultStdlibLibrary: false
            ),
            sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
        _ = context.sourceManager.addFile(
            path: inputPath, contents: Data(declaration.utf8), origin: .bundledStdlib
        )
        try runToKIR(context)
        try LoweringPhase().run(context)
        try CodegenPhase().run(context)
        artifactPath = outputBase + ".kklib"
    }
    return try #require(artifactPath)
}

private func runJavaMemberSema(
    source: String,
    surface: String,
    libraryPath: String?,
    declaration: String,
    expectErrors: Bool,
    check: (DiagnosticEngine) -> Void
) throws {
    let inputs = libraryPath == nil ? [declaration, source] : [source]
    try withTemporaryFiles(contents: inputs) { paths in
        let context = CompilationContext(
            options: CompilerOptions(
                moduleName: "KUU3634_\(surface.replacingOccurrences(of: " ", with: "_"))",
                inputs: paths,
                outputPath: FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString).path,
                emit: .kirDump,
                target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false,
                stdlibLibraryPath: libraryPath,
                allowDefaultStdlibLibrary: false
            ),
            sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
        if libraryPath == nil {
            _ = context.sourceManager.addFile(
                path: paths[0], contents: Data(declaration.utf8), origin: .bundledStdlib
            )
        }
        if expectErrors {
            try? runSema(context)
        } else {
            try runSema(context)
        }
        check(context.diagnostics)
    }
}
