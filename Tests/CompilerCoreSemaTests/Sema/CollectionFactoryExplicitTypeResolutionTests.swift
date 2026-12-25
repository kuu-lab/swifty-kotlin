@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionFactoryExplicitTypeResolutionTests {
    @Test(arguments: [
        "setOf<String>(1)", "mutableSetOf<String>(1)",
        "listOfNotNull<String>(1)", "mutableListOf<String>(1)",
        "hashMapOf<String, String>(1 to \"x\")",
        "linkedMapOf<String, String>(\"key\" to 1)",
        "arrayListOf<String>(1)", "setOf<Int, String>(1)",
    ])
    func explicitTypeArgumentsMustMatchTheActualDeclaration(call: String) throws {
        _ = try semaContext(from: "fun invalid() = \(call)",
                            expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func selectedDeclarationContextualizesExplicitLongArguments() throws {
        let ctx = try semaContext(from: """
        fun a() = setOf<Long>(1)
        fun b() = mutableSetOf<Long>(1, 2)
        fun c() = mutableListOf<Long>(1)
        fun d() = arrayListOf<Long>(1, 2)
        fun e() = hashSetOf<Long>(1)
        fun f() = linkedSetOf<Long>(1)
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var calls = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .call(callee, refs, args, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  !refs.isEmpty,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName == ["kotlin", "collections", ctx.interner.resolve(name)]
                .map { ctx.interner.intern($0) })
            #expect(binding.substitutedTypeArguments == [sema.types.longType])
            for argument in args {
                #expect(sema.bindings.exprType(for: argument.expr) == sema.types.longType)
            }
            calls += 1
        }
        #expect(calls == 6)
    }

    @Test func explicitEmptyAndNullableFactoryArgumentsStillResolve() throws {
        let ctx = try semaContext(from: """
        fun a() = listOfNotNull<String>("a", null)
        fun b() = setOfNotNull<String>(null)
        fun c() = hashMapOf<String, String>("key" to "value")
        fun d() = linkedMapOf<String, String>("key" to "value")
        fun e() = mutableMapOf<String, String>("key" to "value")
        fun f() = emptyList<String>()
        fun g() = emptySet<Long>()
        fun h() = emptyMap<String, String>()
        fun i() = mapOf<String, String>()
        fun j() = listOf<Long>()
        fun k() = setOf<Long>()
        fun l() = mutableListOf<Long>()
        fun m() = mutableSetOf<Long>()
        fun n() = arrayListOf<Long>()
        fun o() = mutableMapOf<String, String>()
        fun p() = hashMapOf<String, String>()
        fun q() = linkedMapOf<String, String>()
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var calls = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .call(callee, refs, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  !refs.isEmpty,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName == ["kotlin", "collections", ctx.interner.resolve(name)]
                .map { ctx.interner.intern($0) })
            #expect(binding.substitutedTypeArguments.count == refs.count)
            calls += 1
        }
        #expect(calls == 17)
    }
}
