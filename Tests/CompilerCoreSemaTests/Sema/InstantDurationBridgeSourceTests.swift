@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct InstantDurationBridgeSourceTests {
    @Test
    func durationDifferenceUsesThePrivateRawNanosecondsBridge() throws {
        let ctx = makeContextFromSource(
            """
            import kotlin.time.*

            fun difference(end: Instant, start: Instant): Duration = end - start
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
        let bridgeName = "__kk_instant_until"
        let owner = ["kotlin", "time", "Instant"].map(ctx.interner.intern)
        let name = ctx.interner.intern(bridgeName)
        #expect(sema.bundledIndex.contains(owner: owner, name: name, arity: 1))
        #expect(sema.symbols.lookupAll(fqName: owner + [name]).isEmpty)
        #expect(!ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains(bridgeName)
        })

        let calls = memberCallExprIDs(named: bridgeName, in: ast, interner: ctx.interner)
        try #require(calls.count == 2, "Instant.minus and Instant.elapsed each invoke the bridge")
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let declaration = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: declaration.id))
            #expect(declaration.visibility == .private)
            #expect(!sema.symbols.isSyntheticStubSymbol(declaration.id))
            #expect(sema.symbols.externalLinkName(for: declaration.id) == "kk_instant_until")
            #expect(signature.returnType == sema.types.longType)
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

    @Test
    func noStdlibRetainsTheLegacyRawBridge() throws {
        let ctx = makeContextFromSource(
            """
            import kotlin.time.Instant

            fun rawDifference(start: Instant, end: Instant): Long = start.__kk_instant_until(end)
            """,
            emit: .kirDump,
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let synthetic = try #require(ctx.symbol("kotlin.time.Instant.__kk_instant_until"))
        #expect(sema.symbols.isSyntheticStubSymbol(synthetic))
        let signature = try #require(sema.symbols.functionSignature(for: synthetic))
        #expect(signature.returnType == sema.types.longType)
        var calls = 0
        for declaration in kir.arena.declarations {
            guard case let .function(function) = declaration else { continue }
            for instruction in function.body {
                guard case let .call(symbol, name, args, _, canThrow, _, _, _) = instruction,
                      ctx.interner.resolve(name) == "kk_instant_until"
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
