@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionFlatMapArgumentShapeTests {
    @Test(arguments: [
        "listOf(1,2).flatMap(1)",
        "listOf(1,2).flatMap()",
        "listOf(1,2).flatMap(1,2)",
        "setOf(1,2).flatMap(1)",
        "setOf(1,2).flatMap()",
        "setOf(1,2).flatMap(1,2)",
    ])
    func rejectsNonTransformAndIncorrectArity(call: String) throws {
        _ = try semaContext(from: "fun invalid() = \(call)",
            expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test(arguments: ["List", "Set"])
    func resolvesLexicalShapesAndPreservesCallableValues(receiver: String) throws {
        let factory = receiver == "List" ? "listOf" : "setOf"
        let ctx = try semaContext(from: """
        package probe
        fun \(receiver)<Int>.flatMap(a: Int, b: Int): String = "own:" + (a+b)
        fun \(receiver)<Int>.flatMap(a: Int): String = "scalar:" + a
        fun ownMulti(): String = \(factory)(1,2).flatMap(1,2)
        fun ownScalar(): String = \(factory)(1,2).flatMap(3)
        fun lists(f: (Int)->List<Int>): List<Int> = \(factory)(1,2).flatMap(f)
        fun sequences(f: (Int)->Sequence<Int>): List<Int> = \(factory)(1,2).flatMap(f)
        fun iterables(f: (Int)->Iterable<Int>): List<Int> = \(factory)(1,2).flatMap(f)
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ctx.interner.resolve(name) == "flatMap"
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(targets.sorted() == Array(repeating: "kotlin.collections.flatMap", count: 3)
            + ["probe.flatMap", "probe.flatMap"])
    }

    @Test(arguments: [
        "fun invalid(xs: Set<Int>, f: (Int)->Sequence<Int>?) = xs.flatMap(f)",
        "fun invalid(xs: Set<Int>, f: (String)->Sequence<Int>) = xs.flatMap(f)",
        "fun invalid(xs: List<Int>, f: (Int)->Sequence<Int>?) = xs.flatMap(f)",
        "fun invalid(xs: List<Int>, f: (String)->Sequence<Int>) = xs.flatMap(f)",
    ])
    func rejectsInapplicableSequenceReturningFunctionValues(source: String) throws {
        _ = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func setSequenceReturningValueSelectsActualSequenceTransformDeclaration() throws {
        let ctx = try semaContext(from: """
            fun check(xs: Set<Int>, f: (Int)->Sequence<Int>): List<Int> = xs.flatMap(f)
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(firstExprID(in: ast) { _, expression in
            if case let .memberCall(_, name, _, _, range) = expression {
                return ctx.sourceManager.origin(of: range.start.file) == .user
                    && ctx.interner.resolve(name) == "flatMap"
            }
            return false
        })
        let binding = try #require(sema.bindings.callBinding(for: call))
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        let receiver = try #require(signature.receiverType)
        let owner = try #require(resolveClassTypeSymbol(receiver, sema: sema)?.symbol)
        #expect(owner.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "Iterable"])
        let parameter = try #require(signature.parameterTypes.first)
        guard case let .functionType(transform) = sema.types.kind(of: parameter) else {
            Issue.record("Expected sequence transform function type")
            return
        }
        let returnOwner = try #require(resolveClassTypeSymbol(transform.returnType, sema: sema)?.symbol)
        #expect(returnOwner.fqName.map(ctx.interner.resolve) == ["kotlin", "sequences", "Sequence"])
    }

    @Test(arguments: ["List", "Set"], ["Iterable", "List", "Collection", "Set", "Bag"])
    func rejectsInapplicableIterableReturningFunctionValues(receiver: String, returned: String) throws {
        let resultType = returned == "Bag" ? "Bag" : "\(returned)<Int>"
        let declaration = returned == "Bag" ? "interface Bag : Iterable<Int>" : ""
        for transform in ["(String)->\(resultType)", "(Int)->\(resultType)?"] {
            _ = try semaContext(from: """
                \(declaration)
                fun invalid(xs: \(receiver)<Int>, f:\(transform)) = xs.flatMap(f)
                """, expecting: [.error(atLeast: true)], includeStdlib: true)
        }
    }

    @Test(arguments: ["Iterable", "List", "Collection", "Set", "Bag"])
    func typedFlattenableValuesPreserveSourceAndLexicalSelection(returned: String) throws {
        let resultType = returned == "Bag" ? "Bag" : "\(returned)<Int>"
        let declaration = returned == "Bag" ? "interface Bag : Iterable<Int>" : ""
        let ctx = try semaContext(from: """
            package probe
            \(declaration)
            fun List<Int>.flatMap(f:(String)->\(resultType)): String = "list:" + f("abc").toList().size
            fun Set<Int>.flatMap(f:(String)->\(resultType)): String = "set:" + f("abc").toList().size
            fun a(xs:List<Int>, f:(Int)->\(resultType)): List<Int> = xs.flatMap(f)
            fun b(xs:Set<Int>, f:(Int)->\(resultType)): List<Int> = xs.flatMap(f)
            fun c(xs:List<Int>, f:(String)->\(resultType)): String = xs.flatMap(f)
            fun d(xs:Set<Int>, f:(String)->\(resultType)): String = xs.flatMap(f)
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return ctx.interner.resolve(name) == "flatMap"
        }
        var names: [String] = []
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            names.append(callee.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(names.sorted() == [
            "kotlin.collections.flatMap", "kotlin.collections.flatMap",
            "probe.flatMap", "probe.flatMap",
        ])
    }

    @Test func listNamedSequenceTransformPreservesCanonicalAndLexicalOverload() throws {
        let ctx = try semaContext(from: """
            package probe
            fun List<Int>.flatMap(f:(String)->Sequence<Int>): String = "own:" + f("abc").toList().size
            fun a(xs:List<Int>, f:(Int)->Sequence<Int>): List<Int> = xs.flatMap(f)
            fun b(xs:List<Int>, f:(String)->Sequence<Int>): String = xs.flatMap(f)
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return ctx.interner.resolve(name) == "flatMap"
        }
        var names: [String] = []
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            names.append(callee.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(names.sorted() == ["kotlin.collections.flatMap", "probe.flatMap"])
    }
}
