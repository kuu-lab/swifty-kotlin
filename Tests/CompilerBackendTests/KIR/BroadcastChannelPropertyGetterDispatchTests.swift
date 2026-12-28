@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Testing

@Suite
struct BroadcastChannelPropertyGetterDispatchTests {
    @Test
    func lowersBroadcastChannelPropertyReadToItsInterfaceGetterSlot() throws {
        let source = """
        import kotlinx.coroutines.channels.BroadcastChannel

        fun readSendState(channel: BroadcastChannel<Int>): Boolean = channel.isClosedForSend
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = CompilerTestSupport.makeCompilationContext(
                inputs: [path],
                emit: .kirDump,
                allowDefaultStdlibLibrary: false
            )
            try runToLowering(ctx)
            try assertNoDiagnosticErrors(ctx)

            let sema = try #require(ctx.sema)
            let module = try #require(ctx.kir)
            let body = try findKIRFunctionBody(named: "readSendState", in: module, interner: ctx.interner)
            let property = try #require(sema.symbols.lookup(fqName: [
                "kotlinx", "coroutines", "channels", "SendChannel", "isClosedForSend",
            ].map(ctx.interner.intern)))
            let interfaceSymbol = try #require(sema.symbols.parentSymbol(for: property))
            let expectedSlot = try #require(kirInterfacePropertyGetterSlot(
                interfaceProperty: property,
                interfaceSymbol: interfaceSymbol,
                sema: sema,
                interner: ctx.interner
            ))
            let expectedInterfaceTypeID = RuntimeTypeCheckToken.stableNominalTypeID(
                symbol: interfaceSymbol,
                sema: sema,
                interner: ctx.interner
            )
            let expectedGetter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)
            let calls = body.compactMap { instruction -> (SymbolID?, InternedString, [KIRExprID], KIRDispatchKind)? in
                guard case let .virtualCall(symbol, callee, _, arguments, _, _, _, dispatch) = instruction else {
                    return nil
                }
                return (symbol, callee, arguments, dispatch)
            }
            let getterCall = try #require(calls.first { $0.1 == ctx.interner.intern("get") })
            #expect(getterCall.0 == expectedGetter)
            #expect(getterCall.2.isEmpty)
            guard case let .itableDynamic(interfaceTypeID, methodSlot) = getterCall.3 else {
                Issue.record("Expected dynamic interface property dispatch, got \(getterCall.3)")
                return
            }
            #expect(interfaceTypeID == expectedInterfaceTypeID)
            #expect(methodSlot == expectedSlot)

            let loweringContext = KIRLoweringContext()
            loweringContext.initializeSyntheticLambdaSymbolAllocator(sema: sema)
            let driver = KIRLoweringDriver(ctx: loweringContext)
            let callLowerer = CallLowerer(driver: driver)
            let bridgeCallee = try #require([expectedGetter, property].first {
                callLowerer.isChannelRuntimeBridgeCallee($0, sema: sema)
            })
            let readFunction = try findKIRFunction(named: "readSendState", in: module, interner: ctx.interner)
            let receiverParameter = try #require(readFunction.params.first)
            let dispatchArena = KIRArena()
            let dispatchReceiver = dispatchArena.appendExpr(
                .symbolRef(receiverParameter.symbol),
                type: receiverParameter.type
            )
            let dispatchResult = dispatchArena.appendTemporary(
                type: try #require(sema.symbols.propertyType(for: property))
            )
            let plannedInstruction = try #require(callLowerer.tryEmitVirtualDispatch(
                chosenCallee: bridgeCallee,
                calleeName: sema.symbols.externalLinkName(for: bridgeCallee)
                    .map(ctx.interner.intern) ?? sema.symbols.symbol(bridgeCallee)?.name ?? ctx.interner.intern("get"),
                receiverExpr: nil,
                loweredReceiverID: dispatchReceiver,
                isSuperCall: false,
                finalArguments: [dispatchReceiver],
                result: dispatchResult,
                sema: sema,
                arena: dispatchArena,
                interner: ctx.interner
            ))
            guard case let .virtualCall(symbol, callee, receiver, arguments, result, _, _, dispatch) = plannedInstruction else {
                Issue.record("Expected the Lean property getter plan to emit a virtual call, got \(plannedInstruction)")
                return
            }
            #expect(symbol == expectedGetter)
            #expect(callee == ctx.interner.intern("get"))
            #expect(receiver == dispatchReceiver)
            #expect(arguments.isEmpty)
            #expect(result == dispatchResult)
            #expect(dispatch == .itableDynamic(
                interfaceTypeID: expectedInterfaceTypeID,
                methodSlot: expectedSlot
            ))
        }
    }

    @Test
    func executesBroadcastChannelGetterThroughNativeItableDispatch() throws {
        try assertKotlinOutput(
            """
            import kotlinx.coroutines.channels.BroadcastChannel

            fun main() {
                val channel: BroadcastChannel<Int> = BroadcastChannel(4)
                println(channel.isClosedForSend)
                channel.close()
                println(channel.isClosedForSend)
            }
            """,
            moduleName: "BroadcastChannelPropertyGetterDispatch",
            expected: "false\ntrue\n",
            allowDefaultStdlibLibrary: false,
            prepareTestStdlibCache: false
        )
    }

    @Test
    func channelBridgeRecognitionUsesExactPrefixesForNamesAndSymbols() {
        let fixture = makeSemaModule()
        let lowerer = CallLowerer(driver: KIRLoweringDriver(ctx: KIRLoweringContext()))
        let name = fixture.interner.intern("bridgeProbe")
        let symbol = fixture.symbols.define(
            kind: .function, name: name, fqName: [name], declSite: nil, visibility: .public
        )
        let cases: [(String?, Bool)] = [
            (nil, false),
            ("", false),
            ("kk_channel_", true),
            ("__kk_channel_", true),
            ("kk_channel_probe", true),
            ("__kk_channel_probe", true),
            ("kk_channel", false),
            ("__kk_channel", false),
            ("___kk_channel_probe", false),
            ("prefix_kk_channel_probe", false),
            ("KK_channel_probe", false),
        ]
        for (link, expected) in cases {
            if let link {
                fixture.symbols.setExternalLinkName(link, for: symbol)
            } else {
                fixture.symbols.clearExternalLinkName(for: symbol)
            }
            #expect(lowerer.isChannelRuntimeBridgeName(link) == expected)
            #expect(lowerer.isChannelRuntimeBridgeCallee(symbol, sema: fixture.ctx) == expected)
        }
    }
}
