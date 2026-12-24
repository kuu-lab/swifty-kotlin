@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct InstantDurationBridgeSourceTests {
    enum Bridge: String, CaseIterable, Sendable {
        case difference = "until"
        case ordering = "compare"

        var sourceName: String { "__kk_instant_\(rawValue)" }
        var runtimeName: String { "kk_instant_\(rawValue)" }
        var resultName: String { self == .difference ? "Long" : "Int" }
        var bundledCallCount: Int { self == .difference ? 2 : 1 }

        func resultType(_ sema: SemaModule) -> TypeID {
            self == .difference ? sema.types.longType : sema.types.intType
        }
    }

    @Test(arguments: Bridge.allCases)
    func bundledOperationsUsePrivateRuntimeBridges(bridge: Bridge) throws {
        let ctx = makeContextFromSource(
            """
            import kotlin.time.*

            fun difference(end: Instant, start: Instant): Duration = end - start
            fun ordering(lhs: Instant, rhs: Instant): Int = lhs.compareTo(rhs)
            fun boundaries(value: Instant): Boolean = value.isDistantPast || value.isDistantFuture
            fun add(value: Instant, duration: Duration): Instant = value + duration
            fun subtract(value: Instant, duration: Duration): Instant = value - duration
            """,
            emit: .kirDump,
            includeStdlib: true,
            allowDefaultStdlibLibrary: false
        )
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let instant = try #require(ctx.symbol("kotlin.time.Instant"))
        let bridgeName = bridge.sourceName
        let owner = ["kotlin", "time", "Instant"].map(ctx.interner.intern)
        let name = ctx.interner.intern(bridgeName)
        #expect(sema.bundledIndex.contains(owner: owner, name: name, arity: 1))
        #expect(sema.symbols.lookupAll(fqName: owner + [name]).isEmpty)
        #expect(!ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains(bridgeName)
        })

        let calls = memberCallExprIDs(named: bridgeName, in: ast, interner: ctx.interner)
        try #require(calls.count == bridge.bundledCallCount)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let declaration = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: declaration.id))
            #expect(declaration.visibility == .private)
            #expect(!sema.symbols.isSyntheticStubSymbol(declaration.id))
            #expect(sema.symbols.externalLinkName(for: declaration.id) == bridge.runtimeName)
            #expect(signature.returnType == bridge.resultType(sema))
            #expect(!signature.isSuspend)
            let receiver = try #require(signature.receiverType)
            guard case let .classType(receiverType) = sema.types.kind(of: receiver) else {
                Issue.record("Expected Instant as the bridge's extension receiver")
                continue
            }
            #expect(receiverType.classSymbol == instant)
            #expect(signature.parameterTypes == [receiver])
        }
        if bridge == .difference {
            let duration = try #require(ctx.symbol("kotlin.time.Duration"))
            let sourceOnly = [
                ("is_distant_past", false), ("is_distant_future", false),
                ("plus_duration", true), ("minus_duration", true),
            ]
            for (suffix, takesDuration) in sourceOnly {
                let bridgeName = "__kk_instant_\(suffix)"
                let memberName = ctx.interner.intern(bridgeName)
                #expect(sema.symbols.lookupAll(fqName: owner + [memberName]).isEmpty)
                #expect(sema.bundledIndex.contains(owner: owner, name: memberName, arity: takesDuration ? 1 : 0))
                let calls = memberCallExprIDs(named: bridgeName, in: ast, interner: ctx.interner)
                try #require(calls.count == 1)
                let call = try #require(calls.first)
                let binding = try #require(sema.bindings.callBinding(for: call))
                let declaration = try #require(sema.symbols.symbol(binding.chosenCallee))
                let signature = try #require(sema.symbols.functionSignature(for: declaration.id))
                #expect(declaration.visibility == .private)
                #expect(!sema.symbols.isSyntheticStubSymbol(declaration.id))
                #expect(sema.symbols.externalLinkName(for: declaration.id) == "kk_instant_\(suffix)")
                let receiver = try #require(signature.receiverType)
                guard case let .classType(receiverType) = sema.types.kind(of: receiver) else {
                    Issue.record("Expected Instant bridge receiver")
                    continue
                }
                #expect(receiverType.classSymbol == instant)
                if takesDuration {
                    #expect(signature.returnType == receiver)
                    try #require(signature.parameterTypes.count == 1)
                    let parameter = try #require(signature.parameterTypes.first)
                    guard case let .classType(parameterType) = sema.types.kind(of: parameter) else {
                        Issue.record("Expected Duration bridge parameter")
                        continue
                    }
                    #expect(parameterType.classSymbol == duration)
                } else {
                    #expect(signature.parameterTypes.isEmpty)
                    #expect(signature.returnType == sema.types.booleanType)
                }
            }
        }
    }

    @Test(arguments: Bridge.allCases)
    func noStdlibRetainsTheLegacyRawBridge(bridge: Bridge) throws {
        let ctx = makeContextFromSource(
            """
            import kotlin.time.Instant

            fun rawBridge(lhs: Instant, rhs: Instant): \(bridge.resultName) = lhs.\(bridge.sourceName)(rhs)
            """,
            emit: .kirDump,
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let synthetic = try #require(ctx.symbol("kotlin.time.Instant.\(bridge.sourceName)"))
        #expect(sema.symbols.isSyntheticStubSymbol(synthetic))
        let signature = try #require(sema.symbols.functionSignature(for: synthetic))
        #expect(signature.returnType == bridge.resultType(sema))
        var calls = 0
        for declaration in kir.arena.declarations {
            guard case let .function(function) = declaration else { continue }
            for instruction in function.body {
                guard case let .call(symbol, name, args, _, canThrow, _, _, _) = instruction,
                      ctx.interner.resolve(name) == bridge.runtimeName
                else { continue }
                #expect(symbol == synthetic)
                #expect(args.count == 2)
                #expect(!canThrow)
                calls += 1
            }
        }
        #expect(calls == 1)
    }
    @Test func noStdlibDoesNotInventSourceOnlyInstantBridges() throws {
        let ctx = makeContextFromSource("""
        import kotlin.time.Instant
        import kotlin.time.Duration
        fun past(value: Instant): Boolean = value.__kk_instant_is_distant_past()
        fun future(value: Instant): Boolean = value.__kk_instant_is_distant_future()
        fun add(value: Instant, duration: Duration): Instant = value.__kk_instant_plus_duration(duration)
        fun subtract(value: Instant, duration: Duration): Instant = value.__kk_instant_minus_duration(duration)
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        for suffix in ["is_distant_past", "is_distant_future", "plus_duration", "minus_duration"] {
            let member = ["kotlin", "time", "Instant", "__kk_instant_\(suffix)"].map(ctx.interner.intern)
            #expect(sema.symbols.lookupAll(fqName: member).isEmpty)
        }
    }

}
