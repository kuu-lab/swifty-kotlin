#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

struct JVMCatalogNominalSourceScanTests {
    @Test(arguments: [false, true])
    func qualifiedNominalsFollowOwnedSourcesAndProducerMode(stdlibOnly: Bool) throws {
        let sources = SourceManager()
        let options = CompilerOptions(
            moduleName: "CatalogNominals", inputs: [], outputPath: "probe.jar",
            emit: .jvmJar, target: .hostDefault(), stdlibOnly: stdlibOnly
        )
        let context = CompilationContext(
            options: options, sourceManager: sources,
            diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        func add(_ path: String, _ text: String, _ origin: SourceOrigin) -> FileID {
            sources.addFile(path: path, contents: Data(text.utf8), origin: origin)
        }
        let catalog = add("Catalog.kt", """
            package alpha.beta
            public data class Value(val x: Int)
            private typealias Alias = Value
            object Singleton
            fun ordinary() = 1
            """, .residualStdlib)
        let jdk = add("Platform.kt", """
            package alpha.other
            public interface Value
            """, .residualStdlib)
        let noPackage = add("Root.kt", "class IgnoredRoot", .residualStdlib)
        _ = add("User.kt", "package user.pkg\nclass UserNominal", .user)
        _ = add("Unowned.kt", "package alpha.beta\nclass Unowned", .residualStdlib)
        context.jvmStdlibDeclarationFiles.formUnion([catalog, noPackage])
        context.jvmJDKPlatformDeclarationFiles.insert(jdk)

        var expected: Set<String> = [
            "alpha/beta/Value", "alpha/beta/Alias", "alpha/beta/Singleton", "alpha/other/Value",
        ]
        if stdlibOnly { expected.insert("user/pkg/UserNominal") }
        #expect(try JVMStdlibCatalog.nominalNames(in: context) == expected)
    }
}
#endif
