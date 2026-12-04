@testable import CompilerCore
import Testing
import TestStdlibCache
@testable import CompilerTestSupport

@Suite
struct ChannelUpperBoundMemberTests {
    private func compile(_ source: String, useArtifact: Bool) throws -> CompilationContext {
        if useArtifact { TestStdlibCache.shared.prepare() }
        var result: CompilationContext?
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                emit: .executable,
                allowDefaultStdlibLibrary: useArtifact
            )
            try runSema(ctx)
            result = ctx
        }
        return try #require(result)
    }

    @Test(arguments: [false, true])
    func channelUpperBoundMembersUseReadableElementTypesAndKeepControls(useArtifact: Bool) throws {
        let ctx = try compile("""
        import kotlinx.coroutines.channels.Channel

        suspend fun <C : Channel<Int>> allowed(ch: C): Int = ch.receive()
        suspend fun <C : Channel<out Int>> outProjection(ch: C): Int = ch.receive()
        suspend fun <C : Channel<*>> starProjection(ch: C): Any? = ch.receive()
        suspend fun <C : Channel<in Int>> inProjection(ch: C): Any? = ch.receive()
        fun <C : Any> nonChannel(ch: C) { ch.receive() }
        fun <C : Channel<Int>> nonSuspend(ch: C) { ch.receive() }
        """, useArtifact: useArtifact)

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(
            named: "receive",
            in: ast,
            path: ctx.options.inputs[0],
            ctx: ctx,
            interner: ctx.interner
        )
        #expect(calls.count == 6)
        guard calls.count == 6 else { return }

        #expect(calls.prefix(4).map { sema.bindings.exprType(for: $0) } == [
            sema.types.intType,
            sema.types.intType,
            sema.types.nullableAnyType,
            sema.types.nullableAnyType,
        ])
        let receiveName = ["kotlinx", "coroutines", "channels", "Channel", "receive"].map(ctx.interner.intern)
        for call in calls.prefix(4) {
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.symbol(chosen)?.fqName == receiveName)
            #expect(sema.symbols.functionSignature(for: chosen)?.isSuspend == true)
        }

        #expect(sema.bindings.callBinding(for: calls[4]) == nil,
                "A non-Channel upper bound must not gain receive()")
        let nonSuspendCallee = try #require(sema.bindings.callBinding(for: calls[5])?.chosenCallee)
        #expect(sema.symbols.functionSignature(for: nonSuspendCallee)?.isSuspend == true)

        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0308" },
                "A Channel-bound receive call must still require a suspend context: \(ctx.diagnostics.diagnostics)")
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0002" || $0.code == "KSWIFTK-SEMA-0024"
        }, "The non-Channel control must reject receive(): \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func channelUpperBoundVisitsIntersectionsAndCapturesInOrder() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let sema = SemaModule(symbols: symbols, types: types, bindings: BindingTable(), diagnostics: DiagnosticEngine())
        let classifier = ReceiverClassifier(sema: sema, interner: interner)

        func define(_ path: [String], kind: SymbolKind) -> SymbolID {
            let name = path.map(interner.intern)
            return symbols.define(
                kind: kind, name: name[name.count - 1], fqName: name, declSite: nil,
                visibility: .public, flags: []
            )
        }

        let channel = define(["kotlinx", "coroutines", "channels", "Channel"], kind: .interface)
        let derived = define(["example", "Derived"], kind: .interface)
        let otherChannel = define(["example", "Channel"], kind: .interface)
        let root = define(["R"], kind: .typeParameter)
        let cycle = define(["S"], kind: .typeParameter)
        types.setNominalDirectSupertypes([channel], for: derived)

        let rootType = types.make(.typeParam(TypeParamType(symbol: root)))
        let cycleType = types.make(.typeParam(TypeParamType(symbol: cycle, nullability: .nullable)))
        let first = types.make(.classType(ClassType(classSymbol: derived, args: [.out(types.intType)])))
        let later = types.make(.classType(ClassType(classSymbol: channel, args: [.invariant(types.stringType)])))
        let unrelated = types.make(.classType(ClassType(classSymbol: otherChannel)))
        let intersection = types.make(.intersection([cycleType, unrelated, types.makeNullable(first), later]))
        symbols.setTypeParameterUpperBounds([intersection], for: root)
        symbols.setTypeParameterUpperBounds([rootType], for: cycle)

        #expect(classifier.channelUpperBoundType(of: rootType) == first)
        #expect(classifier.channelUpperBoundType(of: cycleType) == first)
        #expect(classifier.channelUpperBoundType(of: intersection) == nil)
        #expect(classifier.channelUpperBoundType(of: first) == nil)

        let inner = types.make(.typeParam(TypeParamType(
            symbol: cycle,
            capture: CapturedTypeBounds(identity: 0, lower: types.nothingType, upper: types.makeNullable(later))
        )))
        let outer = types.make(.typeParam(TypeParamType(
            symbol: root, nullability: .nullable,
            capture: CapturedTypeBounds(identity: 1, lower: types.nothingType, upper: inner)
        )))

        #expect(classifier.channelUpperBoundType(of: outer) == later)

        symbols.setTypeParameterUpperBounds([cycleType], for: root)
        #expect(classifier.channelUpperBoundType(of: rootType) == nil)
    }
}
