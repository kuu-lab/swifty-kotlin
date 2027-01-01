@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testImplicitCollectionIndexingImportsPropertyGetters() throws {
        let ctx = try kirContext(from: """
        fun <T> List<T>.end(): Int = lastIndex
        fun Collection<*>.positions(): IntRange = indices
        fun <T> legacy(list: List<T>, collection: Collection<T>): Int =
            list.lastIndex() + list.indices().last + collection.indices().last
        """, stdlibLibraryPath: try Self.buildStdlibArtifact())
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        for (name, receiver, caller) in [("lastIndex", "List", "end"), ("indices", "Collection", "positions")] {
            let path = ["kotlin", "collections", name].map(ctx.interner.intern)
            let properties = sema.symbols.lookupAll(fqName: path).filter { candidate in
                guard let type = sema.symbols.extensionPropertyReceiverType(for: candidate),
                      case let .classType(nominal) = sema.types.kind(of: type),
                      let owner = sema.symbols.symbol(nominal.classSymbol)
                else { return false }
                return ctx.interner.resolve(owner.name) == receiver
            }
            try #require(properties.count == 1)
            let property = properties[0]
            #expect(sema.symbols.isSourceBackedSymbol(property))
            let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
            let body = try findKIRFunctionBody(named: caller, in: module, interner: ctx.interner)
            #expect(body.contains { instruction in
                guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                return symbol == getter
            })
        }
    }

    @Test(arguments: [false, true], [0, 2])
    func testCollectionIndexingResolvesGenericPropertyGetters(useArtifact: Bool, optimization: Int) throws {
        try assertStdlibArtifactDiffCase(
            "collection_indexing.kt",
            moduleName: "CollectionIndexingConsumer",
            expected: "-1\n0\n-1\n82\n3\n82\n3\n0\n2\n2\n0\n2\n4\n2\n2\n6\n",
            useArtifact: useArtifact,
            optimization: optimization,
            checkEmptyStderr: true
        )
    }
}
