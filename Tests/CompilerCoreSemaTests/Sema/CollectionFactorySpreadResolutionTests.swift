@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionFactorySpreadResolutionTests {
    @Test(arguments: [
        "listOfNotNull(*Box(1))", "setOf(*Box(1))",
        "mutableSetOf(*Box(1))", "mutableListOf(*IntArray())",
    ])
    func spreadRequiresARealArgumentArray(call: String) throws {
        _ = try semaContext(from: """
        package shadows
        class Box<T>(val value: T)
        class IntArray
        fun invalid() = \(call)
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func spreadResultUsesTheDeclaredElementTypeRatherThanTheArrayType() throws {
        let ctx = try semaContext(from: """
        fun one(): Int = setOf(*arrayOf(1, 2)).first()
        fun two(): Int = mutableSetOf(*arrayOf(1, 2)).first()
        fun three(): String = setOfNotNull(*arrayOf("a", null)).first()
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
    }

    @Test func spreadBindsTheOrdinaryVarargFactoryDeclaration() throws {
        let ctx = try semaContext(from: """
        fun a() = listOfNotNull(*arrayOf("a", null, "b"))
        fun b() = setOf(*arrayOf(1, 2))
        fun c() = mutableSetOf(*arrayOf(1, 2))
        fun d() = mutableListOf(*arrayOf(3, 4))
        fun e() = setOfNotNull(*arrayOf("a", null, "b"))
        fun f() = hashSetOf(*arrayOf(1, 2))
        fun g() = linkedSetOf(*arrayOf(1, 2))
        fun h() = arrayListOf(*arrayOf(3, 4))
        fun i() = mutableMapOf(*arrayOf("a" to 1, "b" to 2))
        fun j() = hashMapOf(*arrayOf("a" to 1))
        fun k() = linkedMapOf(*arrayOf("a" to 1))
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let expected = Set([
            "listOfNotNull", "setOf", "mutableSetOf", "mutableListOf",
            "setOfNotNull", "hashSetOf", "linkedSetOf", "arrayListOf",
            "mutableMapOf", "hashMapOf", "linkedMapOf",
        ])
        let ast = try #require(ctx.ast)
        var found: Set<String> = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, args, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  args.contains(where: \.isSpread),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  expected.contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName == ["kotlin", "collections", ctx.interner.resolve(name)]
                .map { ctx.interner.intern($0) })
            #expect(sema.symbols.functionSignature(for: symbol.id)?.valueParameterIsVararg == [true])
            // listOfNotNull is an ordinary bundled Kotlin function, not a
            // registered runtime-factory rewrite. Both routes must preserve
            // the declaration's selected vararg shape.
            if ctx.interner.resolve(name) != "listOfNotNull" {
                #expect(sema.wellKnownSymbols.collectionFactory(for: symbol.id) != nil)
            }
            found.insert(ctx.interner.resolve(name))
        }
        #expect(found == expected)
    }
}
