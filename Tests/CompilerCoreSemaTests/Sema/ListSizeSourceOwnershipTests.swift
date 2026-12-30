import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ListSizeSourceOwnershipTests {
    @Test
    func sourceFreeListKeepsLegacySize() throws {
        try verify(sourceMode: .bare)
    }

    @Test
    func partialCollectionSourceKeepsLegacyListSize() throws {
        try verify(sourceMode: .partial)
    }

    @Test
    func bundledListOwnsCheckedSize() throws {
        try verify(sourceMode: .bundled)
    }

    private enum SourceMode: Equatable {
        case bare, partial, bundled
    }

    private func verify(sourceMode: SourceMode) throws {
        let source = """
            fun direct(xs: List<Int>): Int = xs.size
            fun safe(xs: List<Int>?): Int? = xs?.size
            fun List<Int>.implicit(): Int = size
            fun caught(xs: List<Int>): Int = try {
                xs.size
            } catch (ex: Throwable) {
                -1
            }
            fun boundReference(xs: List<Int>): Int {
                val getter: () -> Int = xs::size
                return getter()
            }
            fun unboundReference(xs: List<Int>): Int {
                val getter: (List<Int>) -> Int = List<Int>::size
                return getter(xs)
            }
            class UserSize(val size: Int)
            fun own(user: UserSize): Int = user.size
            """
        let sourceExtras = """
            class CustomList : AbstractList<Int>() {
                override val size: Int get() = 7
                override fun get(index: Int): Int = index
            }
            fun custom(xs: CustomList): Int = xs.size
            """
        try withTemporaryFile(contents: source + (sourceMode == .bundled ? "\n" + sourceExtras : "")) { path in
            let ctx = makeCompilationContext(
                inputs: [path], includeStdlib: sourceMode == .bundled, allowDefaultStdlibLibrary: false
            )
            if sourceMode == .partial {
                let sources = try BundledStdlib.collectBundledStdlibSources()
                for name in [
                    "__bundled_kotlin/internal/Annotations.kt",
                    "__bundled_kotlin/UnsafeVariance.kt",
                    "__bundled_kotlin/collections/Collection.kt",
                ] {
                    let file = try #require(sources.first { $0.path == name })
                    _ = ctx.sourceManager.addFile(path: file.path, contents: file.contents, origin: .bundledStdlib)
                }
            }
            try runToLowering(ctx)
            let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            let details = errors.map { error in
                let path = error.primaryRange.map { ctx.sourceManager.path(of: $0.start.file) } ?? "<unknown>"
                return "\(path):\(error.primaryRange?.start.offset ?? 0): \(error.code) \(error.message)"
            }.joined(separator: "\n")
            try #require(errors.isEmpty, Comment(rawValue: details))
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let owner = ["kotlin", "collections", "List"].map(ctx.interner.intern)
            let name = ctx.interner.intern("size")
            let linked = sourceMode == .bundled
            let index = BundledDeclarationIndex.build(ast: ast, sourceManager: ctx.sourceManager, interner: ctx.interner)
            #expect(index.containsSourceLinkedMemberProperty(
                owner: owner, name: name, link: "__kk_list_size_checked"
            ) == linked)
            let candidates = sema.symbols.lookupAll(fqName: owner + [name]).filter {
                sema.symbols.symbol($0)?.kind == .property
            }
            #expect(candidates.count == 1)
            let property = try #require(candidates.first)
            let symbol = try #require(sema.symbols.symbol(property))
            #expect(sema.symbols.propertyType(for: property) == sema.types.intType)
            #expect(sema.symbols.externalLinkName(for: property) == (linked
                ? "__kk_list_size_checked" : "__kk_collection_size"))
            if linked {
                #expect(symbol.flags.contains(.abstractType))
                #expect(sema.symbols.isSourceBackedSymbol(property))
                let site = try #require(symbol.declSite)
                #expect(ctx.sourceManager.path(of: site.start.file) == "__bundled_kotlin/collections/List/List.kt")
            } else {
                #expect(sema.symbols.isSyntheticStubSymbol(property))
            }

            let kir = try #require(ctx.kir)
            let functions = kir.arena.declarations.compactMap { decl -> KIRFunction? in
                guard case let .function(value) = decl else { return nil }
                return value
            }
            func hasCall(_ function: KIRFunction, named expected: String, throwing: Bool? = nil) -> Bool {
                function.body.contains { inst in
                    guard case let .call(_, callee, args, _, canThrow, _, _, _) = inst else { return false }
                    return ctx.interner.resolve(callee) == expected && args.count == 1
                        && (throwing == nil || canThrow == throwing)
                }
            }
            for readerName in ["direct", "safe", "implicit", "caught"] {
                let reader = try #require(functions.first { ctx.interner.resolve($0.name) == readerName })
                if linked {
                    #expect(hasCall(reader, named: "__kk_list_size_checked", throwing: true), Comment(rawValue: readerName))
                    #expect(!hasCall(reader, named: "__kk_list_check_modification"))
                    #expect(!hasCall(reader, named: "__kk_list_size"))
                    #expect(!hasCall(reader, named: "__kk_collection_size"))
                    if readerName == "caught" {
                        let checked = try #require(reader.body.first { inst in
                            guard case let .call(_, callee, _, _, _, _, _, _) = inst else { return false }
                            return ctx.interner.resolve(callee) == "__kk_list_size_checked"
                        })
                        guard case let .call(_, _, _, _, true, thrown?, _, _) = checked else {
                            Issue.record("Checked size catch must carry original throw slot")
                            continue
                        }
                        #expect(reader.body.contains { inst in
                            guard case let .jumpIfNotNull(value, _) = inst else { return false }
                            return value == thrown
                        })
                    }
                } else {
                    #expect(hasCall(reader, named: "__kk_list_size") || hasCall(reader, named: "__kk_collection_size"),
                            Comment(rawValue: readerName))
                    #expect(!hasCall(reader, named: "__kk_list_size_checked"))
                }
            }
            let references = allExprIDs(in: ast, path: path, ctx: ctx) { id, expr in
                guard case let .callableRef(_, member, _) = expr else { return false }
                return member == name && isUserSourceExpr(id, in: ctx)
            }
            #expect(references.count == 2)
            for reference in references {
                let target = try #require(sema.bindings.identifierSymbol(for: reference))
                #expect(sema.bindings.callableRefKind(for: reference) == .propertyRef)
                #expect(target == property || sema.symbols.accessorOwnerProperty(for: target) == property)
            }
            if linked {
                let getterFunctions = functions.filter { hasCall($0, named: "__kk_list_size_checked", throwing: true) }
                let generatedAccessors = getterFunctions.filter { function in
                    function.body.contains { inst in
                        guard case let .call(calleeSymbol, callee, _, _, _, _, _, _) = inst else { return false }
                        return calleeSymbol == property && ctx.interner.resolve(callee) == "__kk_list_size_checked"
                    }
                }
                #expect(!generatedAccessors.isEmpty)
                for accessor in generatedAccessors {
                    #expect(!hasCall(accessor, named: "__kk_list_check_modification"))
                }
                let custom = try #require(functions.first { ctx.interner.resolve($0.name) == "custom" })
                #expect(!hasCall(custom, named: "__kk_list_size_checked"))
            }
            let own = try #require(functions.first { ctx.interner.resolve($0.name) == "own" })
            #expect(!hasCall(own, named: "__kk_list_size_checked"))
        }
    }
}
