import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ListIteratorDeclarationTests {
    @Test
    func sourceFreeIteratorRetainsLegacyABI() throws {
        try verifyIteratorDeclaration(includeStdlib: false)
    }

    @Test
    func bundledIteratorOwnsCheckedABI() throws {
        try verifyIteratorDeclaration(includeStdlib: true)
    }

    private func verifyIteratorDeclaration(includeStdlib: Bool) throws {
        let source = """
            fun direct(xs: List<Int>): Iterator<Int> = xs.iterator()
            fun safe(xs: List<Int>?): Iterator<Int>? = xs?.iterator()
            fun List<Int>.implicit(): Iterator<Int> = iterator()
            fun mutable(xs: MutableList<Int>): MutableIterator<Int> = xs.iterator()
            fun loop(xs: List<Int>): Int {
                var result = 0
                for (x in xs) result += x
                return result
            }
            fun caught(xs: List<Int>): Int = try {
                xs.iterator().next()
            } catch (ex: IllegalStateException) {
                -1
            }
            fun caughtLoop(xs: List<Int>): Int = try {
                var result = 0
                for (x in xs) result += x
                result
            } catch (ex: IllegalStateException) {
                -1
            }
            class UserIterable {
                fun iterator(): Int = 17
            }
            fun user(value: UserIterable): Int = value.iterator()
            """
        // Source-free mode does not declare the IllegalStateException subtype;
        // use its actual available Throwable contract for the compatibility row.
        let input = includeStdlib ? source : source.replacingOccurrences(of: "IllegalStateException", with: "Throwable")
        try withTemporaryFile(contents: input) { path in
            let ctx = makeCompilationContext(
                inputs: [path], includeStdlib: includeStdlib, allowDefaultStdlibLibrary: false
            )
            try runToLowering(ctx)
            let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            let details = errors.map { error in
                let path = error.primaryRange.map { ctx.sourceManager.path(of: $0.start.file) } ?? "<unknown>"
                return "\(path):\(error.primaryRange?.start.offset ?? 0): \(error.code) \(error.message)"
            }.joined(separator: "\n")
            try #require(errors.isEmpty, Comment(rawValue: details))
            let sema = try #require(ctx.sema)
            let symbols = sema.symbols.lookupAll(
                fqName: ["kotlin", "collections", "List", "iterator"].map(ctx.interner.intern)
            ).filter { sema.symbols.symbol($0)?.kind == .function }
            #expect(symbols.count == 1)
            let symbol = try #require(symbols.first)
            let expected = includeStdlib ? "__kk_list_iterator_checked" : "kk_list_iterator"
            #expect(sema.symbols.externalLinkName(for: symbol) == expected)
            if includeStdlib {
                let site = try #require(sema.symbols.symbol(symbol)?.declSite)
                #expect(ctx.sourceManager.path(of: site.start.file) == "__bundled_kotlin/collections/List/List.kt")
                #expect(sema.symbols.isSourceBackedSymbol(symbol))
                #expect(sema.symbols.symbol(symbol)?.flags.contains(.abstractType) == true)
            } else {
                #expect(sema.symbols.isSyntheticStubSymbol(symbol))
            }
            let kir = try #require(ctx.kir)
            let functions = kir.arena.declarations.compactMap { decl -> KIRFunction? in
                guard case let .function(function) = decl else { return nil }
                return function
            }
            for name in ["direct", "safe", "implicit", "loop", "caught", "caughtLoop"] {
                let reader = try #require(functions.first { ctx.interner.resolve($0.name) == name })
                // Bare for-loops have no source iterator binding and use the
                // pre-existing generic Iterable acquisition with its throw channel.
                let loopFallback = !includeStdlib && (name == "loop" || name == "caughtLoop")
                let expectedCall = loopFallback ? "kk_iterable_iterator" : expected
                #expect(reader.body.contains { inst in
                    guard case let .call(_, callee, args, _, canThrow, _, _, _) = inst else { return false }
                    return ctx.interner.resolve(callee) == expectedCall && args.count == 1
                        && (!(includeStdlib || loopFallback) || canThrow)
                }, Comment(rawValue: name))
                if includeStdlib && (name == "caught" || name == "caughtLoop") {
                    let acquisition = try #require(reader.body.first { inst in
                        guard case let .call(_, callee, _, _, _, _, _, _) = inst else { return false }
                        return ctx.interner.resolve(callee) == expectedCall
                    })
                    guard case let .call(_, _, _, _, true, thrown?, _, _) = acquisition else {
                        Issue.record("Checked acquisition in try must have a thrown result: \(name)")
                        continue
                    }
                    #expect(reader.body.contains { inst in
                        guard case let .jumpIfNotNull(value, _) = inst else { return false }
                        return value == thrown
                    }, Comment(rawValue: name))
                }
                if includeStdlib {
                    #expect(!reader.body.contains { inst in
                        guard case let .call(_, callee, _, _, _, _, _, _) = inst else { return false }
                        return ["kk_list_iterator", "kk_list_iterator_hasNext", "kk_list_iterator_next"]
                            .contains(ctx.interner.resolve(callee))
                    }, Comment(rawValue: name))
                }
            }
            for name in ["mutable", "user"] {
                let reader = try #require(functions.first { ctx.interner.resolve($0.name) == name })
                #expect(!reader.body.contains { inst in
                    guard case let .call(_, callee, _, _, _, _, _, _) = inst else { return false }
                    return ctx.interner.resolve(callee) == "__kk_list_iterator_checked"
                }, Comment(rawValue: name))
            }
        }
    }
}
