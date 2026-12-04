#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct FlowBuilderLeanMigrationTests {
    private static let flowDeclarations = """
    package kotlinx.coroutines.flow

    interface FlowCollector<in T> {
        suspend fun emit(value: T)
    }
    suspend fun <T> emitAll(flow: Flow<T>) {}
    """

    @Test
    func selectsBuilderElements() throws {
        let cases = [
            ("fun result() = flow { }", "Any"),
            ("fun result(): Flow<*> = flow { }", "Any"),
            ("fun result(): Flow<*> = flow { emit(1) }", "Int"),
            ("fun result(): Flow<Any> = flow<Long> { emit(1) }", "Long"),
            ("fun result(): Flow<Long> = flow { emit(1) }", "Long"),
            ("fun result(source: Flow<String>) = flow { emitAll(source) }", "String"),
            ("fun result(source: Flow<*>) = flow { emitAll(source); emit(1) }", "Int"),
            ("fun result(source: Flow<String>) = flow { emitAll(source); emit(1) }", "Any"),
        ]
        let sources = cases.enumerated().map { index, testCase in
            """
            package testcase\(index)
            import kotlinx.coroutines.flow.*
            \(testCase.0)
            """
        }
        let ctx = try semaContext(from: sources + [Self.flowDeclarations], includeStdlib: false)
        for (index, (declaration, expectedElement)) in cases.enumerated() {
            let (sema, call) = try flowCall(in: ctx, path: ctx.options.inputs[index])
            let elementType = try #require(sema.bindings.flowElementType(forExpr: call))
            #expect(sema.types.renderType(elementType) == expectedElement, "\(declaration)")
        }
    }

    @Test
    func nestedFlowCollectorShadowsBuilderEmit() throws {
        let ctx = try semaContext(from: ["""
        import kotlinx.coroutines.flow.*

        fun withCollector(receiver: FlowCollector<String>, block: suspend FlowCollector<String>.() -> Unit) {}

        class Enclosing {
            fun emit(value: Int) {}

            fun result(other: FlowCollector<String>) = flow {
                withCollector(other) { emit("other") }
                emit(1)
            }
        }
        """, Self.flowDeclarations], includeStdlib: false)
        let path = ctx.options.inputs[0]
        let (sema, call) = try flowCall(in: ctx, path: path)
        #expect(sema.bindings.flowElementType(forExpr: call) == sema.types.intType)

        let ast = try #require(ctx.ast)
        let emits = unqualifiedCalls(named: "emit", in: ast, path: path, ctx: ctx)
        #expect(emits.count == 2)
        let boundEmits = emits.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }
        let callee = try #require(boundEmits.first)
        #expect(boundEmits.count == 1)
        #expect(sema.symbols.symbol(callee)?.fqName.map(ctx.interner.resolve) == [
            "kotlinx", "coroutines", "flow", "FlowCollector", "emit",
        ])
    }

    @Test
    func leanOnlyLooksUpEmitFromAnEligibleReceiver() {
        let receiver = SymbolID(rawValue: 0)
        for (hasSession, hasReceiver, currentThis, outerThis, expected) in [
            (true, false, receiver, nil, false),
            (true, true, nil, nil, false),
            (true, true, receiver, receiver, false),
            (true, true, receiver, nil, true),
            (true, true, receiver, .invalid, true),
            (false, true, nil, nil, true),
        ] as [(Bool, Bool, SymbolID?, SymbolID?, Bool)] {
            #expect(LeanParser.shouldLookupFlowBuilderEmit(
                hasSession: hasSession, hasReceiver: hasReceiver, currentThis: currentThis, outerThis: outerThis
            ) == expected)
        }
    }

    @Test
    func leanDecodesConcreteProjectionsAndIgnoresStar() {
        let type = TypeID(rawValue: .min)
        for projection in [TypeArg.invariant(type), .in(type), .out(type)] {
            #expect(LeanParser.flowBuilderElementPlan(
                preferred: nil, projection: projection, hasEmissions: true
            ) == .fixed(type))
        }
        #expect(LeanParser.flowBuilderElementPlan(
            preferred: nil, projection: .star, hasEmissions: true
        ) == .joinEmissions)
        #expect(LeanParser.flowBuilderElementPlan(
            preferred: nil, projection: .star, hasEmissions: false
        ) == .noEvidence)
    }

    private func flowCall(in ctx: CompilationContext, path: String) throws -> (SemaModule, ExprID) {
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = unqualifiedCalls(named: "flow", in: ast, path: path, ctx: ctx)
        #expect(calls.count == 1)
        return (sema, try #require(calls.first))
    }

    private func unqualifiedCalls(
        named name: String, in ast: ASTModule, path: String, ctx: CompilationContext
    ) -> [ExprID] {
        allExprIDs(in: ast, path: path, ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(calleeName, _) = ast.arena.expr(callee)
            else { return false }
            return ctx.interner.resolve(calleeName) == name
        }
    }
}
#endif
