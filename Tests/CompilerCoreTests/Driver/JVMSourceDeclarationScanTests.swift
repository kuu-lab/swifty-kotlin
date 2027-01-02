#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

struct JVMSourceDeclarationScanTests {
    @Test
    func classpathSourceNamesUseUserPackageAndNestedDeclarations() {
        let sources = SourceManager()
        let options = CompilerOptions(
            moduleName: "DeclaredNames", inputs: ["Named.kt", "Root.kt"], outputPath: "probe.jar",
            emit: .jvmJar, target: .hostDefault(), includeStdlib: false
        )
        let context = CompilationContext(
            options: options, sourceManager: sources,
            diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        _ = sources.addFile(path: "Named.kt", contents: Data("""
            package example.deep
            class Outer {
                class Nested {
                    object Leaf
                }
                interface Contract
                fun local() {
                    class NotADeclaredMember
                }
            }
            interface Top
            object Singleton
            typealias Alias = Top
            """.utf8), origin: .user)
        _ = sources.addFile(path: "Root.kt", contents: Data("class Root".utf8), origin: .user)
        _ = sources.addFile(path: "Injected.kt",
                            contents: Data("package ignored\nclass Imported".utf8), origin: .residualStdlib)
        let names = JVMPreparationClasspathPlan.sourceDeclarations(in: context)
        #expect(names.packages == ["example/deep", ""])
        #expect(names.classes == [
            "example/deep/Outer", "example/deep/Outer$Nested", "example/deep/Outer$Nested$Leaf",
            "example/deep/Outer$Contract", "example/deep/Top", "example/deep/Singleton", "Root",
        ])
    }
}
#endif
