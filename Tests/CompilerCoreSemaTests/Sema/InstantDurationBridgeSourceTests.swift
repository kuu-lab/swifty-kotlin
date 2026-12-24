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
}
