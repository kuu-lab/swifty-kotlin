#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct JVMConsoleBindingTests {
    @Test
    func directConsoleInstructionsRequireConsumerCatalogAndQualifiedName() throws {
        let sourceManager = SourceManager()
        let options = CompilerOptions(
            moduleName: "ConsoleContract", inputs: ["main.kt"], outputPath: "app.jar",
            emit: .jvmJar, target: .hostDefault(), includeStdlib: false
        )
        let context = CompilationContext(
            options: options, sourceManager: sourceManager,
            diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try JVMStdlibCatalog.injectDeclarations(into: context)
        let console = try #require(context.jvmStdlibDeclarationFiles.first {
            sourceManager.path(of: $0) == "<kswiftk-jvm>/console.kt"
        })
        #expect(context.jvmConsumerEmittedStdlibFiles.contains(console))
        func symbol(_ file: FileID, _ names: [String], kind: SymbolKind = .function) -> SemanticSymbol {
            let range = SourceRange(start: SourceLocation(file: file, offset: 0),
                                    end: SourceLocation(file: file, offset: 1))
            return SemanticSymbol(id: SymbolID(rawValue: 0), kind: kind,
                                  name: context.interner.intern(names.last!),
                                  fqName: names.map(context.interner.intern),
                                  declSite: range, visibility: .public, flags: [])
        }
        func newline(_ file: FileID, _ names: [String], kind: SymbolKind = .function) -> Bool? {
            JVMFunctionBuilder.catalogConsoleNewline(for: symbol(file, names, kind: kind), in: context)
        }
        let printName = ["kotlin", "io", "print"]
        let printlnName = ["kotlin", "io", "println"]
        #expect(newline(console, printName) == false)
        #expect(newline(console, printlnName) == true)
        #expect(newline(console, ["kotlin", "other", "println"]) == nil)
        #expect(newline(console, ["kotlin", "io", "unsupported"]) == nil)
        #expect(newline(console, ["kotlin", "io", "Owner", "println"]) == nil)
        #expect(newline(console, printlnName, kind: .property) == nil)

        let renamed = sourceManager.addFile(path: "renamed-catalog.kt", contents: sourceManager.contents(of: console), origin: .residualStdlib)
        context.jvmStdlibDeclarationFiles.insert(renamed)
        context.jvmConsumerEmittedStdlibFiles.insert(renamed)
        #expect(newline(renamed, printName) == false)
        #expect(newline(renamed, printlnName) == true)

        let user = sourceManager.addFile(path: "<kswiftk-jvm>/console-lookalike.kt", contents: sourceManager.contents(of: console), origin: .user)
        #expect(newline(user, printlnName) == nil)
        let producer = sourceManager.addFile(path: "producer-console.kt", contents: sourceManager.contents(of: console), origin: .user)
        context.jvmStdlibDeclarationFiles.insert(producer)
        #expect(newline(producer, printlnName) == nil)
        // A residual source with the exact legacy filename is not sufficient
        // once its consumer registration is absent.
        context.jvmConsumerEmittedStdlibFiles.remove(console)
        #expect(newline(console, printlnName) == nil)
    }
}
#endif
