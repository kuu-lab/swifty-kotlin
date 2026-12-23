import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SetIteratorDeclarationTests {
    @Test
    func declaredSetIteratorUsesThrowingABI() throws {
        let source = """
            fun readIterator(set: Set<Int>): Iterator<Int> = set.iterator()
            fun readSafeIterator(set: Set<Int>?): Iterator<Int>? = set?.iterator()
            fun readListIterator(list: List<Int>): Iterator<Int> = list.iterator()
            fun readCollectionIterator(collection: Collection<Int>): Iterator<Int> = collection.iterator()
            class UserIterator {
                fun iterator(): Int = 17
            }
            fun readUserIterator(value: UserIterator): Int = value.iterator()
            """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path])
            let bundled = try BundledStdlib.collectBundledStdlibSources()
            for name in [
                "__bundled_kotlin/internal/Annotations.kt",
                "__bundled_kotlin/UnsafeVariance.kt",
                "__bundled_kotlin/collections/Collection.kt",
                "__bundled_kotlin/collections/Set.kt",
            ] {
                let file = try #require(bundled.first { $0.path == name })
                _ = ctx.sourceManager.addFile(path: file.path, contents: file.contents, origin: .bundledStdlib)
            }
            try runToLowering(ctx)
            #expect(!ctx.diagnostics.hasError)
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
            let sema = try #require(ctx.sema)
            let symbols = sema.symbols.lookupAll(fqName: ["kotlin", "collections", "Set", "iterator"].map(ctx.interner.intern)).filter {
                sema.symbols.symbol($0)?.kind == .function
            }
            #expect(symbols.count == 1)
            let symbol = try #require(symbols.first)
            #expect(sema.symbols.symbol(symbol)?.declSite.map { ctx.sourceManager.path(of: $0.start.file) } == "__bundled_kotlin/collections/Set.kt")
            let kir = try #require(ctx.kir)
            let functions = kir.arena.declarations.compactMap { decl -> KIRFunction? in
                guard case let .function(function) = decl else { return nil }
                return function
            }
            for name in ["readIterator", "readSafeIterator"] {
                let reader = try #require(functions.first { ctx.interner.resolve($0.name) == name })
                #expect(reader.body.contains { inst in
                    guard case let .call(_, callee, args, _, canThrow, _, _, _) = inst else { return false }
                    return ctx.interner.resolve(callee) == "__kk_set_iterator_checked" && args.count == 1 && canThrow
                })
            }
            // Unmigrated List/Collection calls retain their prior compatibility route.
            for name in ["readListIterator", "readCollectionIterator"] {
                let reader = try #require(functions.first { ctx.interner.resolve($0.name) == name })
                #expect(reader.body.contains { inst in
                    guard case let .call(_, callee, args, _, _, _, _, _) = inst else { return false }
                    return ctx.interner.resolve(callee) == "kk_list_iterator" && args.count == 1
                })
            }
            let user = try #require(functions.first { ctx.interner.resolve($0.name) == "readUserIterator" })
            #expect(!user.body.contains { inst in
                guard case let .call(_, callee, _, _, _, _, _, _) = inst else { return false }
                return ctx.interner.resolve(callee) == "__kk_set_iterator_checked"
            })
        }
    }
}
