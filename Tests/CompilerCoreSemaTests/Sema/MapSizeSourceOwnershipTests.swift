import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapSizeSourceOwnershipTests {
    @Test(arguments: [false, true])
    func nominalSizeUsesDeclaredCheckedRuntimeRoute(withSourceLink: Bool) throws {
        let source = """
        fun readMapSize(map: Map<String, Int>): Int = map.size
        fun readSafeMapSize(map: Map<String, Int>?): Int? = map?.size
        fun Map<String, Int>.readImplicitMapSize(): Int = size
        class UserSize(val size: Int)
        fun readUserSize(user: UserSize): Int = user.size
        fun readMapSizeReference(map: Map<String, Int>): Int {
            val getter: () -> Int = map::size
            return getter()
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path])
            let sourcePath = "__bundled_kotlin/collections/Map/Map.kt"
            let sources = try BundledStdlib.collectBundledStdlibSources()
            let names = [
                "__bundled_kotlin/internal/Annotations.kt",
                "__bundled_kotlin/UnsafeVariance.kt",
                "__bundled_kotlin/collections/Collection.kt",
                "__bundled_kotlin/collections/Set.kt",
                sourcePath,
            ]
            for name in names {
                let source = try #require(sources.first { $0.path == name })
                let contents: Data
                if name == sourcePath, !withSourceLink {
                    let original = String(decoding: source.contents, as: UTF8.self)
                    let old = original.replacingOccurrences(of: "@KsSymbolName(\"__kk_map_size_checked\")", with: "")
                    #expect(original != old)
                    contents = Data(old.utf8)
                } else {
                    contents = source.contents
                }
                _ = ctx.sourceManager.addFile(path: source.path, contents: contents, origin: .bundledStdlib)
            }

            try runToLowering(ctx)
            #expect(!ctx.diagnostics.hasError, "(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
            let sema = try #require(ctx.sema)
            let owner = ["kotlin", "collections", "Map"].map(ctx.interner.intern)
            let name = ctx.interner.intern("size")
            let ast = try #require(ctx.ast)
            let index = BundledDeclarationIndex.build(ast: ast, sourceManager: ctx.sourceManager, interner: ctx.interner)
            #expect(index.containsSourceLinkedInterfaceProperty(owner: owner, name: name, link: "__kk_map_size_checked") == withSourceLink)
            #expect(!index.containsSourceLinkedInterfaceProperty(owner: owner, name: name, link: "__kk_map_keys"))
            let properties = sema.symbols.lookupAll(fqName: owner + [name]).filter {
                sema.symbols.symbol($0)?.kind == .property
            }
            #expect(properties.count == 1)
            let property = try #require(properties.first)
            let symbol = try #require(sema.symbols.symbol(property))
            #expect(symbol.declSite.map { ctx.sourceManager.path(of: $0.start.file) } == sourcePath)
            #expect(sema.symbols.propertyType(for: property) == sema.types.intType)
            let link = withSourceLink ? "__kk_map_size_checked" : "__kk_map_size"
            #expect(sema.symbols.externalLinkName(for: property) == link)

            let kir = try #require(ctx.kir)
            let functions = kir.arena.declarations.compactMap { decl -> KIRFunction? in
                guard case let .function(function) = decl else { return nil }
                return function
            }
            // Keep legacy direct/safe reads compatible. A fresh source-linked
            // declaration also selects the checked getter on a bare read.
            let readers = ["readMapSize", "readSafeMapSize"] + (withSourceLink ? ["readImplicitMapSize"] : [])
            for readerName in readers {
                let reader = try #require(functions.first { ctx.interner.resolve($0.name) == readerName })
                #expect(reader.body.contains { inst in
                    guard case let .call(_, callee, args, _, canThrow, _, _, _) = inst else { return false }
                    return ctx.interner.resolve(callee) == link && args.count == 1 && canThrow == withSourceLink
                }, "selected declared getter in \(readerName)")
            }
            if withSourceLink {
                let wrapper = try #require(functions.first {
                    ctx.interner.resolve($0.name).hasPrefix("kk_lambda_property_getter_")
                })
                #expect(wrapper.body.contains { inst in
                    guard case let .call(symbol, _, _, _, canThrow, _, _, _) = inst,
                          let symbol else { return false }
                    return canThrow && sema.symbols.functionSignature(for: symbol)?.canThrow == true
                })
            }
            let userReader = try #require(functions.first { ctx.interner.resolve($0.name) == "readUserSize" })
            #expect(!userReader.body.contains { inst in
                guard case let .call(_, callee, _, _, _, _, _, _) = inst else { return false }
                return ctx.interner.resolve(callee) == link
            })
        }
    }
}
