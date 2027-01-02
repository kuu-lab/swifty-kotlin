#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

struct JVMCatalogSourceReferenceSelectionTests {
    @Test
    func optionalProgressionDeclarationsFollowUserSyntax() throws {
        let cases: [(String, SourceOrigin, Bool, Bool)] = [
            ("fun f() = listOf(1).reversed()", .user, false, false),
            ("fun f() = (5 downTo 1).reversed()", .user, true, false),
            ("fun f(r: IntRange) = r.contains(1)", .user, true, false),
            ("fun f(r: CharRange) = r", .user, false, true),
            ("fun f() = \"IntRange\"", .user, false, false),
            ("// IntRange\nfun f() = 1", .user, false, false),
            ("fun f() = (5 downTo 1).reversed()", .residualStdlib, false, false),
            ("fun f(r: CharRange) = r", .residualStdlib, false, false),
        ]
        for (source, origin, intProgression, charProgression) in cases {
            let sources = SourceManager()
            _ = sources.addFile(path: "Selection.kt", contents: Data(source.utf8), origin: origin)
            let options = CompilerOptions(
                moduleName: "CatalogSelection", inputs: ["Selection.kt"], outputPath: "probe.jar",
                emit: .jvmJar, target: .hostDefault(), includeStdlib: false
            )
            let context = CompilationContext(
                options: options, sourceManager: sources,
                diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            let paths = Set(try JVMStdlibCatalog.selectedDeclarations(in: context).map(\.virtualPath))
            #expect(paths.contains("<kswiftk-jvm>/int-progression-functions.kt") == intProgression, "\(source)")
            #expect(paths.contains("<kswiftk-jvm>/char-progression-functions.kt") == charProgression, "\(source)")
        }
    }
}
#endif
