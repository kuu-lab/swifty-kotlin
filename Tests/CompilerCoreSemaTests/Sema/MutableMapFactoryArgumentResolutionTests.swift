@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MutableMapFactoryArgumentResolutionTests {
    @Test(arguments: [
        "mutableMapOf(1)", "hashMapOf(\"bad\")", "linkedMapOf(null)",
        "mutableMapOf(Pair(\"a\",1))",
        "hashMapOf(\"a\" to 1, \"bad\")", "linkedMapOf(\"a\" to 1, 2)",
    ])
    func argumentsMustBePairsWithoutAnExpectedType(call: String) throws {
        _ = try semaContext(from: """
        package shadows
        class Pair<A,B>(val first:A,val second:B)
        fun invalid() = \(call)
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func inferredHashMapPreservesItsDeclaredNominalType() throws {
        let ctx = try semaContext(from: """
        fun make() = hashMapOf("a" to 1)
        fun consume(x: HashMap<String,Int>): Int = x["a"] ?: -1
        fun use(): Int = consume(make())
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ctx.interner.resolve(name) == "hashMapOf"
            else { return nil }
            return id
        }.first)
        let type = try #require(sema.bindings.exprType(for: call))
        let (_, symbol) = try #require(resolveClassTypeSymbol(type, sema: sema))
        #expect(symbol.fqName == ["kotlin", "collections", "HashMap"].map(ctx.interner.intern))
    }

    @Test func ordinaryUntypedFactoryArgumentsRetainValidTypes() throws {
        let ctx = try semaContext(from: """
        fun a() = mutableMapOf("a" to 1, "b" to 2)
        fun b() = hashMapOf("a" to 1, "b" to 2)
        fun c() = linkedMapOf("a" to 1, "b" to 2)
        fun d() = mutableMapOf("a" to null, "b" to 3)
        fun e() = hashMapOf(1 to "a", 2L to "b")
        fun f() = linkedMapOf("a" to 1, "a" to 2)
        fun g() = mutableMapOf(Pair("x", 5))
        fun h() = hashMapOf(1u to 2u)
        fun i() = linkedMapOf("a" to listOf(1, 2))
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var count = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ["mutableMapOf", "hashMapOf", "linkedMapOf"].contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName == ["kotlin", "collections", ctx.interner.resolve(name)]
                .map(ctx.interner.intern))
            #expect(sema.symbols.functionSignature(for: symbol.id)?.valueParameterIsVararg == [true])
            count += 1
        }
        #expect(count == 9)
    }

    @Test func userShadowsStillResolve() throws {
        let ctx = try semaContext(from: """
        package shadows
        fun mutableMapOf(value: Int): String = "own:" + value
        fun hashMapOf(value: Int): String = "hash:" + value
        fun linkedMapOf(value: Int): String = "linked:" + value
        fun own() = mutableMapOf(1)
        fun ownHash() = hashMapOf(2)
        fun ownLinked() = linkedMapOf(3)
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        for name in ["mutableMapOf", "hashMapOf", "linkedMapOf"] {
            let user = try #require(sema.symbols.lookup(fqName: ["shadows", name].map(ctx.interner.intern)))
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == user })
        }
    }
}
