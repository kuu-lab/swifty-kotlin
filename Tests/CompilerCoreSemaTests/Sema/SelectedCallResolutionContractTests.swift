@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SelectedCallResolutionContractTests {
    private static let declarations = """
    class Receiver {
        fun choose(prefix: String, value: Int): Int = value
    }

    fun <T> Receiver.choose(prefix: T, value: String): T = prefix
    @Suppress("UNCHECKED_CAST", "KSWIFTK-SEMA-UNCHECKED-CAST")
    fun <T : String> payload(): T = "nested" as T
    """

    @Test(arguments: [false, true])
    func successfulExtensionKeepsItsReceiverArgumentsAndNestedBinding(implicit: Bool) throws {
        // The explicit member-expression lane additionally exercises contextual
        // inference of the nested call; the implicit lane gives it a type argument.
        let caller = implicit
            ? """
              fun Receiver.probe(): String = choose(value = payload<String>(), prefix = "prefix")
              """
            : """
              fun probe(receiver: Receiver): String = receiver.choose(value = payload(), prefix = "prefix")
              """
        let ctx = makeContextFromSource(Self.declarations + "\n" + caller, includeStdlib: false)
        try runSema(ctx)

        #expect(ctx.diagnostics.diagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let call = try callNamed("choose", in: ctx)
        let bound = try #require(sema.bindings.callBinding(for: call))
        let selected = try #require(sema.symbols.symbol(bound.chosenCallee))
        let signature = try #require(sema.symbols.functionSignature(for: bound.chosenCallee))
        let receiver = try #require(ctx.symbol("Receiver"))

        #expect(selected.fqName == [ctx.interner.intern("choose")])
        #expect(signature.receiverType == sema.types.make(.classType(ClassType(classSymbol: receiver, args: [], nullability: .nonNull))))
        #expect(bound.parameterMapping == [0: 1, 1: 0])
        #expect(bound.substitutedTypeArguments == [sema.types.stringType])
        #expect(sema.bindings.exprType(for: call) == sema.types.stringType)

        let nestedCall = try callNamed("payload", in: ctx)
        let nested = try #require(sema.bindings.callBinding(for: nestedCall))
        #expect(nested.chosenCallee == ctx.symbol("payload"))
        #expect(nested.substitutedTypeArguments == [sema.types.stringType])
        #expect(sema.bindings.exprType(for: nestedCall) == sema.types.stringType)
    }

    @Test
    func probingDoesNotCommitRejectedDiagnosticsOrCandidateState() throws {
        let ctx = makeContextFromSource(Self.declarations, includeStdlib: false)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let receiver = try #require(ctx.symbol("Receiver"))
        let member = try #require(ctx.symbol("Receiver.choose"))
        let extensionFunction = try #require(ctx.symbol("choose"))
        let receiverType = sema.types.make(.classType(ClassType(classSymbol: receiver, args: [], nullability: .nonNull)))
        let call = CallExpr(
            range: makeRange(start: 0, end: 1),
            calleeName: ctx.interner.intern("choose"),
            args: ["value", "prefix"].map {
                CallArg(label: ctx.interner.intern($0), type: sema.types.stringType)
            }
        )
        let candidates = [member, extensionFunction]
        let resolver = OverloadResolver()
        let probe = resolver.probeCall(
            candidates: candidates, call: call, expectedType: nil,
            implicitReceiverType: receiverType, ctx: sema
        )
        #expect(probe.viableCandidates.map(\.symbol) == [extensionFunction])
        #expect(probe.failureDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0473"])
        #expect(ctx.diagnostics.diagnostics.isEmpty)

        let selected = resolver.resolveCall(
            candidates: candidates, call: call, expectedType: nil,
            implicitReceiverType: receiverType, ctx: sema
        )
        #expect(selected.chosenCallee == extensionFunction)
        #expect(selected.parameterMapping == [0: 1, 1: 0])
        #expect(Array(selected.substitutedTypeArguments.values) == [sema.types.stringType])
        #expect(selected.diagnostic == nil)
    }

    @Test
    func noApplicableCandidateKeepsOnlyTheFinalDiagnostic() throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + """
        fun probe(receiver: Receiver): String = receiver.choose(value = true, prefix = "prefix")
        """, includeStdlib: false)
        try runSema(ctx)

        let sema = try #require(ctx.sema)
        let call = try callNamed("choose", in: ctx)
        #expect(sema.bindings.callBinding(for: call) == nil)
        #expect(sema.bindings.exprType(for: call) == sema.types.errorType)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == ["KSWIFTK-SEMA-0473"])
        #expect(errors.first?.primaryRange == ctx.ast?.arena.exprRange(call))
    }

    private func callNamed(_ name: String, in ctx: CompilationContext) throws -> ExprID {
        let ast = try #require(ctx.ast)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            switch expression {
            case let .memberCall(_, member, _, _, _):
                return ctx.interner.resolve(member) == name
            case let .call(callee, _, _, _):
                guard case let .nameRef(identifier, _) = ast.arena.expr(callee) else { return false }
                return ctx.interner.resolve(identifier) == name
            default:
                return false
            }
        }
        #expect(calls.count == 1)
        return try #require(calls.first)
    }
}
