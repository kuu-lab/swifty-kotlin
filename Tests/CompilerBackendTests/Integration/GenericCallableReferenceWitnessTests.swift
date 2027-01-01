@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct GenericCallableReferenceWitnessTests {
    private static let provider = """
        package witnesses
        class Bag<T> {
            fun <R> member(initial: R, step: (R, T) -> R): R = initial
        }
        fun <T, R> Bag<T>.fold(initial: R, step: (R, T) -> R): R = initial
        fun <T, R> free(bag: Bag<T>, initial: R, step: (R, T) -> R): R = initial
        """

    private static let imports = """
        package consumer
        import witnesses.Bag
        import witnesses.fold
        import witnesses.free
        fun ref(acc: Any, item: Long): Any = acc
        """

    private static let valid = imports + """

        fun extensionUse(bag: Bag<Long>) = bag.fold(0, ::ref)
        fun memberUse(bag: Bag<Long>) = bag.member(0, ::ref)
        fun freeUse(bag: Bag<Long>) = free(bag, 0, ::ref)
        fun multi(acc: Any, item: Long): Any = acc
        fun multi(acc: Any, item: String): String = item
        fun overloaded(bag: Bag<Long>) = bag.fold(0, ::multi)
        fun fixed(bag: Bag<Long>) = bag.fold<Long, Any>(0, ::ref)
        fun nearer(bag: Bag<Long>): Int {
            fun ref(acc: Int, item: Long): Int = acc
            return bag.fold(0, ::ref)
        }
        """

    private static let invalid = imports + """

        fun badExtension(bag: Bag<Long>): Int = bag.fold(0, ::ref)
        fun badMember(bag: Bag<Long>): Int = bag.member(0, ::ref)
        fun badFree(bag: Bag<Long>): Int = free(bag, 0, ::ref)
        fun badFixed(bag: Bag<Long>) = bag.fold<Long, Int>(0, ::ref)
        fun wrong(acc: Any, item: String): Any = acc
        fun badItem(bag: Bag<Long>) = bag.member(0, ::wrong)
        fun both(acc: Int, item: Any): Int = acc
        fun both(acc: Any, item: Long): Int = 0
        fun ambiguous(bag: Bag<Long>) = bag.fold(0, ::both)
        """

    @Test
    func sourceReferenceConstrainsSiblingAndReturn() throws {
        try check { source, expected in
            try semaContext(from: [Self.provider, source], expecting: expected)
        }
    }

    @Test
    func importedReferenceConstrainsSiblingAndReturn() throws {
        try withCompiledLibrary(
            source: Self.provider, moduleName: "Witnesses",
            includeStdlib: false, allowDefaultStdlibLibrary: false
        ) { library in
            try check { source, expected in
                try withTemporaryFile(contents: source) { path in
                    let ctx = makeCompilationContext(
                        inputs: [path], searchPaths: [library],
                        includeStdlib: false, allowDefaultStdlibLibrary: false
                    )
                    try runSema(ctx)
                    assertExpectedDiagnostics(expected, in: ctx)
                    return ctx
                }
            }
        }
    }

    private func check(_ compile: (String, [ExpectedDiagnostic]) throws -> CompilationContext) throws {
        let ctx = try compile(Self.valid, [])
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let ref = try #require(ctx.symbol("consumer.ref"))
        let types = sema.types
        try BuildKIRPhase().run(ctx)
        let kir = try #require(ctx.kir)
        for (name, target) in [
            ("extensionUse", "witnesses.fold"), ("memberUse", "witnesses.Bag.member"),
            ("freeUse", "witnesses.free"), ("overloaded", "witnesses.fold"), ("fixed", "witnesses.fold"),
        ] {
            let call = try #require(ast.sortedFiles.flatMap(\.topLevelDecls).compactMap { id -> ExprID? in
                guard case let .funDecl(function) = ast.arena.decl(id),
                      ctx.interner.resolve(function.name) == name,
                      case let .expr(expr, _) = function.body else { return nil }
                return expr
            }.first)
            let callee = try #require(ctx.symbol(target))
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(binding.chosenCallee == callee)
            #expect(binding.substitutedTypeArguments == [types.longType, types.anyType])
            #expect(sema.bindings.exprType(for: call) == types.anyType)
            let arguments: [CallArgument]
            switch ast.arena.expr(call) {
            case let .call(_, _, args, _), let .memberCall(_, _, _, args, _):
                arguments = args
            default:
                Issue.record("Expected a call in \(name)")
                continue
            }
            let reference = try #require(arguments.last?.expr)
            let chosen = try #require(sema.bindings.identifierSymbol(for: reference))
            if name == "overloaded" {
                let signature = try #require(sema.symbols.functionSignature(for: chosen))
                #expect(signature.parameterTypes == [types.anyType, types.longType])
                #expect(signature.returnType == types.anyType)
            } else {
                #expect(chosen == ref)
            }
            let body = try findKIRFunctionBody(named: name, in: kir, interner: ctx.interner)
            #expect(body.contains {
                switch $0 {
                case let .call(symbol, _, _, _, _, _, _, _), let .virtualCall(symbol, _, _, _, _, _, _, _):
                    return symbol == callee
                default:
                    return false
                }
            })
        }
        try LoweringPhase().run(ctx)
        let lowered = try #require(ctx.kir)
        for name in ["extensionUse", "memberUse", "freeUse"] {
            let body = try findKIRFunctionBody(named: name, in: lowered, interner: ctx.interner)
            #expect(body.contains {
                guard case let .constValue(_, .symbolRef(symbol)) = $0 else { return false }
                return symbol == ref
            })
        }
        _ = try compile(Self.invalid, [
            .anySeverity("KSWIFTK-SEMA-0469", count: 3),
            .anySeverity("KSWIFTK-TYPE-0001", count: 3),
            .anySeverity("KSWIFTK-SEMA-0002", count: 1),
        ])
    }
}
