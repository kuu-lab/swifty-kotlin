@testable import CompilerCore
import JVMFrontend
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ImportedExplicitCollectionExtensionTests {
    private func produce(_ source: String, module: String, in root: URL) throws -> String {
        let artifact = root.appendingPathComponent(module).appendingPathExtension("kklib")
        try withTemporaryFile(contents: source) { file in
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: CompilerOptions(
                moduleName: module,
                inputs: [file],
                outputPath: artifact.path,
                emit: .library,
                target: TargetTriple.hostDefault(),
                includeStdlib: false,
                allowDefaultStdlibLibrary: false
            ))
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        let manifest = try Data(contentsOf: artifact.appendingPathComponent("manifest.json"))
        let record = try #require(JSONSerialization.jsonObject(with: manifest) as? [String: Any])
        #expect(record["formatVersion"] as? Int == 2)
        #expect(record["sourceVarargStorageABI"] as? String == "array-v1")
        return artifact.path
    }

    private func checkConsumer(
        _ source: String, libraries: [String], verify: (CompilationContext) throws -> Void
    ) throws {
        try withTemporaryFile(contents: source) { file in
            let ctx = makeCompilationContext(
                inputs: [file], moduleName: "ExplicitLexicalConsumer",
                searchPaths: libraries,
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            do { try runSema(ctx) } catch {
                guard ctx.diagnostics.hasError else { throw error }
            }
            try verify(ctx)
        }
    }

    private func calls(_ ctx: CompilationContext) throws -> [ExprID] {
        let ast = try #require(ctx.ast)
        return ast.arena.exprs.indices.compactMap { index in
            let id = ExprID(rawValue: Int32(index))
            switch ast.arena.expr(id) {
            case .memberCall, .safeMemberCall: return id
            default: return nil
            }
        }
    }

    @Test
    func explicitReceiverOnlyImportedExtensionsUseOrdinaryApplicability() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let first = try produce("""
        package lexical
        fun <T> List<Int>.count(): String = "list"
        fun <T> Sequence<Int>.count(): Int = 991
        fun <T> List<Int>.first(): String = "first"
        fun <T> Sequence<Int>.last(): Int = 992
        fun <T : Number> List<Int>.none(): String = "none"
        fun <T> List<Int>.isEmpty(tag: Int = 1): String = "empty"
        """, module: "ExplicitLexical", in: root)
        let competing = try produce("""
        package second
        fun <T> List<Int>.count(): String = "second"
        fun <T> Sequence<Int>.count(): Int = 992
        """, module: "SecondLexical", in: root)
        let same = try produce("""
        package sameResult
        fun <T> List<Int>.count(): Int = 993
        """, module: "SameResult", in: root)

        try checkConsumer("""
        import lexical.count
        import lexical.first
        import lexical.last
        import lexical.none
        import lexical.isEmpty
        fun listCount(x: List<Int>): String = x.count<String>()
        fun listCountSafe(x: List<Int>?): String? = x?.count<String>()
        fun seqCount(x: Sequence<Int>): Int = x.count<String>()
        fun seqCountSafe(x: Sequence<Int>?): Int? = x?.count<String>()
        fun listFirst(x: List<Int>): String = x.first<String>()
        fun listFirstSafe(x: List<Int>?): String? = x?.first<String>()
        fun seqLast(x: Sequence<Int>): Int = x.last<String>()
        fun seqLastSafe(x: Sequence<Int>?): Int? = x?.last<String>()
        fun bound(x: List<Int>): String = x.none<Int>()
        fun defaulted(x: List<Int>): String = x.isEmpty<String>()
        """, libraries: [first]) { ctx in
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let ids = try calls(ctx)
            try #require(ids.count == 10)
            for id in ids {
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                #expect(symbol.flags.contains(.importedLibrary))
                #expect(symbol.fqName.first.map(ctx.interner.resolve) == "lexical")
                #expect(sema.symbols.externalLinkName(for: binding.chosenCallee)?.isEmpty == false)
                let name = ctx.interner.resolve(symbol.name)
                #expect(binding.substitutedTypeArguments == [name == "none" ? sema.types.intType : sema.types.stringType])
                #expect(binding.parameterMapping.isEmpty)
            }
        }
        try checkConsumer("""
        import sameResult.count
        fun direct(x: List<Int>): Int = x.count<String>()
        fun safe(x: List<Int>?): Int? = x?.count<String>()
        """, libraries: [same]) { ctx in
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let ids = try calls(ctx)
            try #require(ids.count == 2)
            for id in ids {
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                #expect(symbol.flags.contains(.importedLibrary))
                #expect(symbol.fqName.map(ctx.interner.resolve) == ["sameResult", "count"])
                #expect(binding.substitutedTypeArguments == [sema.types.stringType])
            }
        }
        try checkConsumer("""
        import lexical.count
        import second.count
        fun a(x: List<Int>): String = x.count<String>()
        fun b(x: Sequence<Int>): Int = x.count<String>()
        """, libraries: [first, competing]) { ctx in
            #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0003", "KSWIFTK-SEMA-0003"])
            let sema = try #require(ctx.sema)
            for id in try calls(ctx) {
                #expect(sema.bindings.callBinding(for: id) == nil)
            }
        }
        // Loading a library is not authority to use an unimported extension.
        try checkConsumer("""
        fun list(x: List<Int>): Int = x.count<Int>()
        fun sequence(x: Sequence<Int>?): Int? = x?.count<Int>()
        fun local(x: List<Int>): String {
            fun <T> List<Int>.count(): String = "local"
            return x.count<String>()
        }
        """, libraries: [first]) { ctx in
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let bindings = try calls(ctx).compactMap { sema.bindings.callBinding(for: $0) }
            #expect(!bindings.contains {
                sema.symbols.symbol($0.chosenCallee)?.flags.contains(.importedLibrary) == true
            })
            #expect(bindings.contains {
                sema.symbols.symbol($0.chosenCallee)?.flags.contains(.localFunction) == true
                    && $0.substitutedTypeArguments == [sema.types.stringType]
            })
        }
    }
}
