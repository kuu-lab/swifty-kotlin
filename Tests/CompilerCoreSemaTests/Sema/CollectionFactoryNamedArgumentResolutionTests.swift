@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionFactoryNamedArgumentResolutionTests {
    @Test(arguments: [
        "setOf(wrong = 1)", "mutableSetOf(wrong = 1)",
        "listOfNotNull(wrong = 1)", "mutableListOf(wrong = 1)",
        "hashMapOf(wrong = \"a\" to \"b\")",
        "linkedMapOf(wrong = \"a\" to \"b\")", "arrayListOf(wrong = 1)",
        "setOf(elements = 1)", "mutableListOf(elements = 1)",
    ])
    func namedFactoryArgumentsRequireADeclaredParameter(call: String) throws {
        _ = try semaContext(from: "fun invalid() = \(call)",
                            expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func namedArraysSelectVarargAndNamedElementsSelectSingleton() throws {
        let ctx = try semaContext(from: """
        fun a() = setOf(elements = arrayOf(1, 2))
        fun b() = mutableSetOf(elements = arrayOf(1, 2))
        fun c() = listOfNotNull(elements = arrayOf("a", null, "b"))
        fun d() = mutableListOf(elements = arrayOf(1, 2))
        fun e() = hashMapOf(pairs = arrayOf("a" to 1, "b" to 2))
        fun f() = linkedMapOf(pairs = arrayOf("a" to 1, "b" to 2))
        fun g() = arrayListOf(elements = arrayOf(1, 2))
        fun h() = setOfNotNull(elements = arrayOf("a", null, "b"))
        fun i() = hashSetOf(elements = arrayOf(1, 2))
        fun j() = linkedSetOf(elements = arrayOf(1, 2))
        fun k() = mutableMapOf(pairs = arrayOf("a" to 1, "b" to 2))
        fun l() = mapOf(pairs = arrayOf("a" to 1, "b" to 2))
        fun m() = listOf(elements = arrayOf(1, 2))
        fun n() = setOf(element = arrayOf(1, 2))
        fun o() = setOfNotNull(element = arrayOf(1, 2))
        fun p() = listOfNotNull(element = arrayOf(1, 2))
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var count = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, args, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  args.count == 1, let label = args[0].label,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName == ["kotlin", "collections", ctx.interner.resolve(name)]
                .map { ctx.interner.intern($0) })
            let signature = try #require(sema.symbols.functionSignature(for: symbol.id))
            let isVararg = ctx.interner.resolve(label) != "element"
            #expect(signature.valueParameterIsVararg == [isVararg])
            #expect(binding.spreadFlags(for: args, signature: signature) == [isVararg])
            count += 1
        }
        #expect(count == 16)
    }
}
