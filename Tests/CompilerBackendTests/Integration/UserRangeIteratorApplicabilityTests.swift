@testable import CompilerCore
import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct UserRangeIteratorApplicabilityTests {
    private static let provider = """
        package kotlin.ranges
        class IntRange
        class LongRange
        class CharRange
        class IntProgression
        class GoodCounter {
            var n: Int = 0
            operator fun hasNext(): Boolean = n < 3
            operator fun next(): Int { n += 1; return n * 10 }
        }
        class LongProgression {
            operator fun iterator(): GoodCounter = GoodCounter()
        }
        class CharProgression {
            fun iterator(): GoodCounter = GoodCounter()
        }
        open class BaseIterator { operator fun iterator(): GoodCounter = GoodCounter() }
        class UIntRange : BaseIterator()
        class ULongRange
        operator fun ULongRange.iterator(): GoodCounter = GoodCounter()
        """

    @Test(arguments: [false, true])
    func unmarkedUserRangeRequiresOrdinaryIterator(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("RangeOwners.kklib")
        let providerPath = "/virtual/range-owner.kt"
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(
                inputs: [providerPath], moduleName: "RangeOwners", emit: .library,
                outputPath: library.path, includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            _ = producer.sourceManager.addFile(path: providerPath, contents: Data(Self.provider.utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
            try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("manifest.json").path))
        }
        func context(_ source: String) -> CompilationContext {
            let path = "/virtual/range-consumer.kt"
            let ctx = CompilerTestSupport.makeCompilationContext(
                inputs: imported ? [path] : [providerPath, path],
                searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            if !imported {
                _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(Self.provider.utf8))
            }
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
            return ctx
        }
        let invalid = context("""
            package client
            import kotlin.ranges.IntRange
            import kotlin.ranges.LongRange
            import kotlin.ranges.CharRange
            import kotlin.ranges.IntProgression
            import kotlin.ranges.CharProgression
            fun a(x: IntRange): Int { var n = 0; for (v in x) n += 1; return n }
            fun b(x: LongRange): Int { var n = 0; for (v in x) n += 1; return n }
            fun c(x: CharRange): Int { var n = 0; for (v in x) n += 1; return n }
            fun d(x: IntProgression): Int { var n = 0; for (v in x) n += 1; return n }
            fun e(x: CharProgression): Int { var n = 0; for (v in x) n += 1; return n }
            """)
        try CompilerTestSupport.runSema(invalid)
        let sema = try #require(invalid.sema)
        let ast = try #require(invalid.ast)
        for name in ["IntRange", "LongRange", "CharRange", "IntProgression", "CharProgression"] {
            let id = try #require(sema.symbols.lookupNominal(
                fqName: ["kotlin", "ranges", name].map(invalid.interner.intern)
            ))
            let owner = try #require(sema.symbols.symbol(id))
            #expect(owner.kind == .class)
            #expect(sema.symbols.isSourceBackedSymbol(id))
            #expect(owner.flags.contains(.importedLibrary) == imported)
            #expect(!sema.symbols.isImportedStdlibSymbol(id))
            if !imported {
                let file = try #require(sema.symbols.sourceFileID(for: id) ?? owner.declSite?.start.file)
                #expect(invalid.sourceManager.origin(of: file) == .user)
            }
        }
        let errors = invalid.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == Array(repeating: "KSWIFTK-SEMA-0172", count: 5))
        var expectedRanges: Set<SourceRange> = []
        for (i, expr) in ast.arena.exprs.enumerated() {
            guard case let .forExpr(_, iterable, _, _, _) = expr,
                  let range = ast.arena.exprRange(iterable)
            else { continue }
            expectedRanges.insert(range)
            #expect(sema.bindings.loopIterationBinding(for: ExprID(rawValue: Int32(i))) == nil)
            #expect(!sema.bindings.isRangeExpr(iterable))
        }
        #expect(expectedRanges.count == 5)
        #expect(Set(errors.compactMap(\.primaryRange)) == expectedRanges)

        let valid = context("""
            package client
            import kotlin.ranges.LongProgression
            import kotlin.ranges.UIntRange
            import kotlin.ranges.ULongRange
            import kotlin.ranges.iterator
            fun a(x: LongProgression): Int { var n = 0; for (direct in x) n += direct; return n }
            fun b(x: UIntRange): Int { var n = 0; for (inherited in x) n += inherited; return n }
            fun c(x: ULongRange): Int { var n = 0; for (extensionItem in x) n += extensionItem; return n }
            """)
        try CompilerTestSupport.runToKIR(valid)
        try #require(!valid.diagnostics.hasError)
        let validSema = try #require(valid.sema)
        let validAST = try #require(valid.ast)
        let module = try #require(valid.kir)
        let cases = [("a", "direct", ["kotlin", "ranges", "LongProgression", "iterator"]),
                     ("b", "inherited", ["kotlin", "ranges", "BaseIterator", "iterator"]),
                     ("c", "extensionItem", ["kotlin", "ranges", "iterator"])]
        for (name, item, expectedIterator) in cases {
            let matches = validSema.bindings.loopIterationBindings.filter { id, _ in
                if case let .forExpr(variable, _, _, _, _)? = validAST.arena.expr(id) {
                    return variable == valid.interner.intern(item)
                }
                return false
            }
            try #require(matches.count == 1)
            let binding = try #require(matches.first?.value)
            let iterator = try #require(binding.iteratorCall?.chosenCallee)
            #expect(validSema.symbols.symbol(iterator)?.fqName.map(valid.interner.resolve) == expectedIterator)
            #expect(binding.elementType == validSema.types.intType)
            #expect(validSema.symbols.symbol(binding.hasNextCall.chosenCallee)?.fqName.map(valid.interner.resolve)
                == ["kotlin", "ranges", "GoodCounter", "hasNext"])
            #expect(validSema.symbols.symbol(binding.nextCall.chosenCallee)?.fqName.map(valid.interner.resolve)
                == ["kotlin", "ranges", "GoodCounter", "next"])
            let body = try findKIRFunctionBody(named: name, in: module, interner: valid.interner)
            let emitted = body.compactMap { instruction -> SymbolID? in
                switch instruction {
                case let .call(symbol, _, _, _, _, _, _, _): return symbol
                case let .virtualCall(symbol, _, _, _, _, _, _, _): return symbol
                default: return nil
                }
            }
            for selected in [iterator, binding.hasNextCall.chosenCallee, binding.nextCall.chosenCallee] {
                #expect(emitted.filter { $0 == selected }.count == 1)
            }
        }
    }
}
