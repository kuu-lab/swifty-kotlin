@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ExecutableEntryPointSelectorTests {
    @Test(arguments: [false, true])
    func firstFileLevelMainOrderIsPreserved(argsFirst: Bool) throws {
        let noargs = "fun main() {}"
        let args = "fun main(args: Array<String>) {}"
        let context = makeContextFromSource("""
        package entrycontrols
        class Holder { fun main() {} }
        fun helper() { fun main() {} }
        \(argsFirst ? args : noargs)
        \(argsFirst ? noargs : args)
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        try runToKIR(context)
        #expect(!context.diagnostics.hasError)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let kir = try #require(context.kir)
        let symbol = try #require(ExecutableEntryPointSelector.firstFileLevelSymbol(
            ast: ast, bindings: sema.bindings, arena: kir.arena, interner: context.interner,
            symbols: sema.symbols, entryPointFQName: nil
        ))
        let selected = try #require(kir.arena.function(for: symbol))
        #expect(sema.symbols.symbol(symbol)?.fqName.map(context.interner.resolve).joined(separator: ".") == "entrycontrols.main")
        #expect(selected.params.count == (argsFirst ? 1 : 0))
        let bridgeName = context.interner.intern("__kk_process_args_from_argv")
        #expect(sema.symbols.lookup(fqName: [bridgeName]) == nil)
    }

    @Test
    func exactDesignatedFunctionWinsAndMissingDoesNotFallback() throws {
        let context = makeContextFromSource("""
        package entrycontrols
        fun main() {}
        fun launch(args: Array<String>) {}
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        try runToKIR(context)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let kir = try #require(context.kir)
        let launch = try #require(ExecutableEntryPointSelector.firstFileLevelSymbol(
            ast: ast, bindings: sema.bindings, arena: kir.arena, interner: context.interner,
            symbols: sema.symbols, entryPointFQName: "entrycontrols.launch"
        ))
        #expect(sema.symbols.symbol(launch)?.fqName.map(context.interner.resolve).joined(separator: ".") == "entrycontrols.launch")
        #expect(kir.arena.function(for: launch)?.params.count == 1)
        #expect(ExecutableEntryPointSelector.firstFileLevelSymbol(
            ast: ast, bindings: sema.bindings, arena: kir.arena, interner: context.interner,
            symbols: sema.symbols, entryPointFQName: "entrycontrols.missing"
        ) == nil)
    }

    @Test
    func scriptEntryPointWinsOverMainInAnotherFile() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let mainPath = directory.appendingPathComponent("input0.kt").path
        let scriptPath = directory.appendingPathComponent("input1.kts").path
        let context = makeCompilationContext(
            inputs: [mainPath, scriptPath],
            moduleName: "ScriptEntrySelection",
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        _ = context.sourceManager.addFile(path: mainPath, contents: Data("fun main() {}\n".utf8))
        _ = context.sourceManager.addFile(path: scriptPath, contents: Data("""
        var scriptValue = 1
        scriptValue += 1
        """.utf8))
        try runToKIR(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics.map(\.message))")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let kir = try #require(context.kir)
        let symbol = try #require(ExecutableEntryPointSelector.firstFileLevelSymbol(
            ast: ast, bindings: sema.bindings, arena: kir.arena, interner: context.interner,
            symbols: sema.symbols, entryPointFQName: nil
        ))
        let selectedDecl = ast.sortedFiles.lazy.flatMap { $0.topLevelDecls }.first {
            sema.bindings.declSymbols[$0] == symbol
        }
        let declID = try #require(selectedDecl)
        guard case let .funDecl(funDecl)? = ast.arena.decl(declID) else {
            Issue.record("selected entry point is not a function declaration")
            return
        }
        #expect(funDecl.isScriptEntryPoint)
    }

    @Test
    func candidateWithoutKIRBodyIsSkipped() throws {
        let context = makeContextFromSource("""
        fun main(value: Int) {}
        fun main(args: Array<String>) {}
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        try runToKIR(context)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let kir = try #require(context.kir)
        let first = try #require(ExecutableEntryPointSelector.firstFileLevelSymbol(
            ast: ast, bindings: sema.bindings, arena: kir.arena, interner: context.interner,
            symbols: sema.symbols, entryPointFQName: nil
        ))
        let partialArena = KIRArena()
        for declaration in kir.arena.declarations {
            if case let .function(function) = declaration, function.symbol == first { continue }
            _ = partialArena.appendDecl(declaration)
        }
        let selected = try #require(ExecutableEntryPointSelector.firstFileLevelSymbol(
            ast: ast, bindings: sema.bindings, arena: partialArena, interner: context.interner,
            symbols: sema.symbols, entryPointFQName: nil
        ))
        #expect(selected != first)
        #expect(partialArena.function(for: selected) != nil)
    }

    @Test
    func unsupportedFirstMatchingFunctionIsNotSkipped() throws {
        let context = makeContextFromSource("""
        fun main(value: Int) {}
        fun main(args: Array<String>) {}
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        try runToKIR(context)
        #expect(!context.diagnostics.hasError)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let kir = try #require(context.kir)
        let symbol = try #require(ExecutableEntryPointSelector.firstFileLevelSymbol(
            ast: ast, bindings: sema.bindings, arena: kir.arena, interner: context.interner,
            symbols: sema.symbols, entryPointFQName: nil
        ))
        let selected = try #require(kir.arena.function(for: symbol))
        #expect(selected.params.count == 1)
        #expect(selected.params.first?.type == sema.types.intType)
    }
}
