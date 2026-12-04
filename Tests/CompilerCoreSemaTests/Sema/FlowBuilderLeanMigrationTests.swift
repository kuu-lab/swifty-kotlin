#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct FlowBuilderLeanMigrationTests {
    @Test(arguments: [
        ("fun result() = flow { Unit }", "Any"),
        ("fun result(): Flow<*> = flow { Unit }", "Any"),
        ("fun result(): Flow<*> = flow { emit(1) }", "Int"),
        ("fun result(): Flow<Any> = flow<Long> { emit(1) }", "Long"),
        ("fun result(): Flow<Long> = flow { emit(1) }", "Long"),
        ("fun result(source: Flow<String>) = flow { emitAll(source) }", "String"),
        ("fun result(source: Flow<*>) = flow { emitAll(source); emit(1) }", "Int"),
        ("fun result(source: Flow<String>) = flow { emitAll(source); emit(1) }", "Any"),
    ])
    func selectsBuilderElement(_ declaration: String, _ expectedElement: String) throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.*
        \(declaration)
        """)
        let (sema, call) = try flowCall(in: ctx)
        let elementType = try #require(sema.bindings.flowElementType(forExpr: call))
        #expect(sema.types.renderType(elementType) == expectedElement)
    }

    @Test
    func nestedFlowCollectorShadowsBuilderEmit() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.*

        class Enclosing {
            fun emit(value: Int) {}

            fun result(other: FlowCollector<String>) = flow {
                with(other) { emit("other") }
                emit(1)
            }
        }
        """)
        let (sema, call) = try flowCall(in: ctx)
        #expect(sema.bindings.flowElementType(forExpr: call) == sema.types.intType)

        let ast = try #require(ctx.ast)
        let emits = unqualifiedCalls(named: "emit", in: ast, ctx: ctx)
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

    private func flowCall(in ctx: CompilationContext) throws -> (SemaModule, ExprID) {
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = unqualifiedCalls(named: "flow", in: ast, ctx: ctx)
        #expect(calls.count == 1)
        return (sema, try #require(calls.first))
    }

    private func unqualifiedCalls(named name: String, in ast: ASTModule, ctx: CompilationContext) -> [ExprID] {
        allExprIDs(in: ast, path: ctx.options.inputs[0], ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(calleeName, _) = ast.arena.expr(callee)
            else { return false }
            return ctx.interner.resolve(calleeName) == name
        }
    }
}
#endif
