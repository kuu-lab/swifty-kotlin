#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendCollectionIteratorTests {
    @Test func testCodegenCollectionIteratorDoesNotUseRangeIterator() throws {
        let source = """
        fun firstList(values: List<Int>): Int {
            val iterator = values.iterator()
            return if (iterator.hasNext()) iterator.next() else -1
        }

        fun firstSet(values: Set<Int>): Int {
            val iterator = values.iterator()
            return if (iterator.hasNext()) iterator.next() else -1
        }

        fun firstCollection(values: Collection<Int>): Int {
            val iterator = values.iterator()
            return if (iterator.hasNext()) iterator.next() else -1
        }
        """

        let ctx = try loweringContext(from: source, moduleName: "CollectionIteratorRuntime", emit: .kirDump, includeStdlib: true)

        let module = try #require(ctx.kir)
        for functionName in ["firstList", "firstSet", "firstCollection"] {
            let body = try findKIRFunctionBody(named: functionName, in: module, interner: ctx.interner)
            let callees = extractCallees(from: body, interner: ctx.interner)
            #expect(!callees.contains(try runtimeABICallee("range_iterator")), "\(functionName) should not call __kk_range_iterator")
        }
    }

}

@Suite
struct ImplicitMutableIteratorDeclarationAuthorityTests {
    private static let good = """
        package consumer
        fun MutableCollection<Int>.takeImplicit():Int {
            val it:MutableIterator<Int> = iterator()
            val v:Int=it.next()
            it.remove()
            return v
        }
        fun MutableCollection<Int>.takeExplicit():Int {
            val it:MutableIterator<Int> = this.iterator()
            val v:Int=it.next()
            it.remove()
            return v
        }
        fun <T> MutableCollection<T>.generic():MutableIterator<T> = iterator()
        fun MutableCollection<Int>?.safe():MutableIterator<Int>? = this?.iterator()
        fun MutableCollection<Int>.lexical():String {
            fun iterator():String="local"
            return iterator()
        }
        class Outer
        fun <T,R> T.scope(block:T.()->R):R=block()
        fun MutableCollection<Int>.nested(value:Outer):MutableIterator<Int> = value.scope { iterator() }
        """
    private static let bad = """
        package consumer
        fun MutableCollection<Int>.wrong():MutableIterator<String> = iterator()
        fun Collection<Int>.readonly():MutableIterator<Int> = iterator()
        fun Collection<Int>.cannotRemove() { iterator().remove() }
        """

    @Test(arguments: [false, true])
    func declaredMutableIteratorIsNotReplacedByReadOnlyBridge(artifact: Bool) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let declarations: [(String, String?)] = [
            ("collections/AbstractIterator.kt", "public interface Iterator<"),
            ("collections/Iterable.kt", "public interface Iterable<"),
            ("collections/Collection.kt", nil),
            ("collections/MutableIterable.kt", "public interface MutableIterable<"),
            ("collections/MutableIterator.kt", nil),
            ("collections/MutableCollection.kt", nil),
            ("IgnorableReturnValue.kt", nil),
            ("internal/Annotations.kt", "internal annotation class KsSymbolName"),
        ]
        func addDeclarations(to manager: SourceManager) throws {
            for (relative, marker) in declarations {
                let source = try #require(sources.first { $0.path == "__bundled_kotlin/" + relative })
                var text = String(decoding: source.contents, as: UTF8.self)
                if let marker {
                    let start = try #require(text.range(of: marker)).lowerBound
                    let endMarker = relative == "internal/Annotations.kt" ? "\n\n" : "\n}"
                    let end = try #require(text.range(of: endMarker, range: start..<text.endIndex))
                    text = String(text[..<(relative == "internal/Annotations.kt" ? end.lowerBound : end.upperBound)]) + "\n"
                }
                _ = manager.addFile(path: source.path,
                    contents: Data(text.utf8), origin: .bundledStdlib)
            }
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("IteratorAuthority.kklib")
        if artifact {
            let manager = SourceManager()
            try addDeclarations(to: manager)
            let producer = CompilationContext(options: CompilerOptions(
                moduleName: "IteratorAuthority", inputs: [], outputPath: library.path, emit: .library,
                target: CompilerTestSupport.defaultTargetTriple(), includeStdlib: false,
                stdlibOnly: true, allowDefaultStdlibLibrary: false),
                sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
            try runSema(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try BuildKIRPhase().run(producer)
            try LoweringPhase().run(producer)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        }
        func context(_ path: String) throws -> CompilationContext {
            let manager = SourceManager()
            if !artifact { try addDeclarations(to: manager) }
            let ctx = CompilationContext(options: CompilerOptions(
                moduleName: "IteratorConsumer", inputs: [path], outputPath: directory.appendingPathComponent("consumer").path,
                emit: .kirDump, target: CompilerTestSupport.defaultTargetTriple(), includeStdlib: artifact,
                stdlibLibraryPath: artifact ? library.path : nil, allowDefaultStdlibLibrary: false),
                sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
            try runSema(ctx)
            return ctx
        }
        try withTemporaryFile(contents: Self.good) { path in
            let ctx = try context(path)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let mutableIterator = try #require(lookupCollectionIteratorInterface(
                fqName: ["kotlin", "collections", "MutableIterator"].map(ctx.interner.intern), symbols: sema.symbols))
            let iteratorName = ctx.interner.intern("iterator")
            let removeName = ctx.interner.intern("remove")
            var ordinary = 0
            var lexical = 0
            var removes = 0
            for index in ast.arena.exprs.indices {
                let id = ExprID(rawValue: Int32(index))
                guard let range = ast.arena.exprRange(id), ctx.sourceManager.path(of: range.start.file) == path else { continue }
                let name: InternedString
                let safe: Bool
                switch ast.arena.expr(id) {
                case let .call(callee, _, _, _):
                    guard case let .nameRef(n, _) = ast.arena.expr(callee) else { continue }
                    (name, safe) = (n, false)
                case let .memberCall(_, n, _, _, _): (name, safe) = (n, false)
                case let .safeMemberCall(_, n, _, _, _): (name, safe) = (n, true)
                default: continue
                }
                guard name == iteratorName || name == removeName else { continue }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                #expect(binding.parameterMapping.isEmpty)
                if name == removeName {
                    removes += 1
                    #expect(selected.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "MutableIterator", "remove"])
                    continue
                }
                let result = try #require(sema.bindings.exprType(for: id))
                if signature.returnType == sema.types.stringType {
                    lexical += 1
                    #expect(result == sema.types.stringType)
                    continue
                }
                ordinary += 1
                #expect(selected.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "MutableIterable", "iterator"])
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                #expect(sema.symbols.isImportedStdlibSymbol(binding.chosenCallee) == artifact)
                if case let .classType(declared) = sema.types.kind(of: signature.returnType) {
                    #expect(declared.classSymbol == mutableIterator)
                } else { Issue.record("Expected actual mutable iterator signature") }
                let argument = try #require(binding.substitutedTypeArguments.first)
                if case let .classType(actual) = sema.types.kind(of: result) {
                    #expect(actual.classSymbol == mutableIterator)
                    #expect(actual.args == [.invariant(argument)])
                    #expect(actual.nullability == (safe ? .nullable : .nonNull))
                } else { Issue.record("Expected selected mutable iterator result") }
            }
            #expect(ordinary == 5)
            #expect(lexical == 1)
            #expect(removes == 2)
        }
        try withTemporaryFile(contents: Self.bad) { path in
            let ctx = try context(path)
            #expect(ctx.errorDiagnostics.map(\.code).sorted() == [
                "KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0469", "KSWIFTK-SEMA-0469",
            ])
        }
    }
}

#endif
