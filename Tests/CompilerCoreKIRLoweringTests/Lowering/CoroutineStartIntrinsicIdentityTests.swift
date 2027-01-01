@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CoroutineStartIntrinsicIdentityTests {
    @Test
    func ordinaryStartCoroutineOverloadsKeepTheirSelectedCall() throws {
        let ctx = try kirContext(from: """
        package sample
        fun startCoroutineUninterceptedOrReturn(first: Int, second: Int): Int = first + second + 100
        fun startCoroutineUninterceptedOrReturn(first: Int, second: Int, third: Int): Int =
            first + second + third + 200
        suspend fun independent(): Int = 7
        fun ordinaryTwo(): Int = startCoroutineUninterceptedOrReturn(1, 2)
        fun ordinaryThree(): Int = startCoroutineUninterceptedOrReturn(3, 4, 5)
        fun startCoroutineUninterceptedOrReturn(block: suspend () -> Int, marker: Int): Int = marker + 300
        fun ordinaryCallable(): Int {
            val block: suspend () -> Int = { 7 }
            return startCoroutineUninterceptedOrReturn(block, 6)
        }
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let selectedSymbols = Set(sema.symbols.lookupAll(
            fqName: ["sample", "startCoroutineUninterceptedOrReturn"].map(ctx.interner.intern)
        ))
        #expect(selectedSymbols.count == 3)

        func calls(in caller: String, withArity arity: Int) throws -> [SymbolID] {
            let function = try findKIRFunction(named: caller, in: module, interner: ctx.interner)
            return function.body.compactMap { instruction in
                guard case let .call(symbol, _, args, _, _, _, _, _) = instruction,
                      let symbol, selectedSymbols.contains(symbol), args.count == arity
                else { return nil }
                return symbol
            }
        }

        let callers = [("ordinaryTwo", 2), ("ordinaryThree", 3), ("ordinaryCallable", 2)]
        let before = try callers.map { try calls(in: $0.0, withArity: $0.1) }
        #expect(before.allSatisfy { $0.count == 1 })
        #expect(Set(before.flatMap { $0 }).count == 3)

        try CoroutineLoweringPass().run(
            module: module,
            ctx: KIRContext(diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema)
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let after = try callers.map { try calls(in: $0.0, withArity: $0.1) }
        #expect(after == before)
    }
}

@Suite
struct BundledEnumBoxingHelperDemandTests {
    @Test
    func unboxedBundledEnumTransferDoesNotCreateNameHelpers() throws {
        let ctx = try kirContext(
            from: """
            import kotlinx.coroutines.CoroutineStart as BundledStart
            fun passthrough(value: BundledStart): BundledStart = value
            fun direct(): BundledStart = passthrough(BundledStart.DEFAULT)
            """,
            bundledStdlibFiles: ["kotlinx/coroutines/CoroutineStart.kt"]
        )
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let owner = try #require(sema.symbols.lookupNominal(
            fqName: ["kotlinx", "coroutines", "CoroutineStart"].map(ctx.interner.intern)))
        let helper = NameMangler.enumOrdinalToNameHelperName(
            for: try #require(sema.symbols.symbol(owner)), interner: ctx.interner)
        #expect(module.arena.exprTypes.values.contains {
            if case let .classType(type) = sema.types.kind(of: $0) { return type.classSymbol == owner }
            return false
        })
        try LoweringPhase().run(ctx)
        #expect(KIRVerifier.verify(module: module, symbols: sema.symbols, interner: ctx.interner).isEmpty)
        #expect(module.arena.enumOrdinalNameHelperDemands.isEmpty)
        #expect(!module.arena.declarations.compactMap(\.function).contains { $0.name == helper })
    }

    @Test(arguments: [false, true])
    func nullableBundledEnumAcrossSuspendBoundaryMaterializesItsOwnHelperOnly(knownHelpers: Bool) throws {
        let ctx = try kirContext(
            from: """
            import kotlinx.coroutines.CoroutineStart as BundledStart
            enum class CoroutineStart { OTHER }
            fun safe(value: BundledStart?): Boolean? = value?.isLazy
            suspend fun probe(): Boolean? = safe(BundledStart.LAZY)
            fun user(): String = CoroutineStart.OTHER.name
            """,
            bundledStdlibFiles: [
                "kotlinx/coroutines/CoroutineStart.kt",
                "kotlinx/coroutines/channels/BufferOverflow.kt",
            ]
        )
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let bundled = try #require(symbols.lookupNominal(
            fqName: ["kotlinx", "coroutines", "CoroutineStart"].map(ctx.interner.intern)))
        let user = try #require(symbols.lookupNominal(
            fqName: [ctx.interner.intern("CoroutineStart")]))
        let unused = try #require(symbols.lookupNominal(
            fqName: ["kotlinx", "coroutines", "channels", "BufferOverflow"].map(ctx.interner.intern)))
        func helperName(_ owner: SymbolID) throws -> InternedString {
            NameMangler.enumOrdinalToNameHelperName(
                for: try #require(symbols.symbol(owner)), interner: ctx.interner)
        }
        let bundledHelper = try helperName(bundled)
        let userHelper = try helperName(user)
        let unusedHelper = try helperName(unused)
        #expect(bundledHelper != userHelper)
        // A previous declaration phase may already know the generated helper
        // symbols while this KIR module has not materialized their bodies.
        let bundledInfo = try #require(symbols.symbol(bundled))
        var knownOrdinal: SymbolID?
        var knownEntry: (InternedString, SymbolID)?
        if knownHelpers {
            func declaredHelper(_ name: InternedString, parameters: [TypeID]) -> SymbolID {
                let id = symbols.define(
                    kind: .function, name: name, fqName: bundledInfo.fqName + [name],
                    declSite: bundledInfo.declSite, visibility: .public, flags: [.synthetic, .static]
                )
                symbols.setParentSymbol(bundled, for: id)
                symbols.setFunctionSignature(FunctionSignature(
                    parameterTypes: parameters, returnType: sema.types.stringType, isSuspend: false
                ), for: id)
                return id
            }
            knownOrdinal = declaredHelper(bundledHelper, parameters: [sema.types.intType])
            let first = try #require(symbols.orderedEnumEntrySymbols(owner: bundled).first)
            let name = NameMangler.enumEntryNameHelperName(for: first, interner: ctx.interner)
            knownEntry = (name, declaredHelper(name, parameters: []))
        }
        let originalNominals = module.arena.declarations.compactMap { declaration -> SymbolID? in
            guard case let .nominalType(nominal) = declaration else { return nil }
            return nominal.symbol
        }
        #expect(originalNominals.contains(user))
        #expect(!originalNominals.contains(bundled) && !originalNominals.contains(unused))
        #expect(module.arena.exprTypes.values.contains {
            if case let .classType(type) = sema.types.kind(of: $0) { return type.classSymbol == bundled }
            return false
        })
        #expect(!module.arena.declarations.compactMap(\.function).flatMap(\.body).contains {
            if case let .call(_, callee, _, _, _, _, _, _) = $0 { return callee == bundledHelper }
            return false
        })

        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(KIRVerifier.verify(module: module, symbols: symbols, interner: ctx.interner).isEmpty)
        let definitions = module.arena.declarations.compactMap(\.function)
        #expect(module.arena.enumOrdinalNameHelperDemands.contains(bundled))
        #expect(!module.arena.enumOrdinalNameHelperDemands.contains(unused))
        let bundledDefinitions = definitions.filter { $0.name == bundledHelper }
        try #require(bundledDefinitions.count == 1)
        #expect(symbols.parentSymbol(for: bundledDefinitions[0].symbol) == bundled)
        if let knownOrdinal {
            #expect(bundledDefinitions[0].symbol == knownOrdinal)
            #expect(symbols.lookupAll(fqName: bundledInfo.fqName + [bundledHelper]).count == 1)
        }
        if let (name, symbol) = knownEntry {
            #expect(definitions.filter { $0.name == name }.map(\.symbol) == [symbol])
            #expect(symbols.lookupAll(fqName: bundledInfo.fqName + [name]).count == 1)
        }
        #expect(DataEnumSealedSynthesisPass().appendLateEnumOrdinalNameHelpers(
            module: module, sema: sema, interner: ctx.interner).isEmpty)
        #expect(definitions.filter { $0.name == userHelper }.count == 1)
        #expect(!definitions.contains { $0.name == unusedHelper })
        let suspendProbe = try findKIRFunction(named: "kk_suspend_probe", in: module, interner: ctx.interner)
        #expect(suspendProbe.body.contains {
            if case let .call(_, callee, _, _, _, _, _, _) = $0 { return callee == bundledHelper }
            return false
        })
        #expect(!suspendProbe.body.contains {
            if case let .call(_, callee, _, _, _, _, _, _) = $0 { return callee == userHelper }
            return false
        })
    }
}

@Suite
struct CoroutineStartRuntimeLoweringTests {
    @Test(arguments: [
        (nil as String?, "", ""),
        ("DEFAULT", "", ""),
        ("LAZY", "_lazy", "_lazy"),
        ("ATOMIC", "", "_atomic"),
        ("UNDISPATCHED", "_undispatched", "_undispatched"),
    ])
    func syntheticBuildersEmitBothABIs(
        entry: String?, launchSuffix: String, asyncSuffix: String
    ) throws {
        let start = entry.map { "CoroutineStart.\($0)" } ?? "start"
        let ctx = try loweringContext(from: """
        import kotlinx.coroutines.*

        fun consume(value: Int) {}

        fun build(start: CoroutineStart, captured: Int) {
            launch(start = \(start)) { consume(1) }
            launch(start = \(start)) { consume(captured) }
            async(start = \(start)) { 2 }
            async(start = \(start)) { captured }
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let asyncFQName = ["kotlinx", "coroutines", "async"].map(ctx.interner.intern)
        let owners = sema.symbols.lookupAll(fqName: asyncFQName).filter {
            sema.symbols.symbol($0)?.kind == .function
        }
        #expect(owners.count == 2)
        let signatures = owners.compactMap { sema.symbols.functionSignature(for: $0) }
        #expect(signatures.map { $0.parameterTypes.count }.sorted() == [1, 2])
        #expect(signatures.allSatisfy { $0.receiverType == nil })
        #expect(owners.allSatisfy { sema.symbols.symbol($0)?.flags.contains(.synthetic) == true })
        let module = try #require(ctx.kir)
        let function = try findKIRFunction(named: "build", in: module, interner: ctx.interner)
        let selected = extractCallees(from: function.body, interner: ctx.interner).filter {
            $0.hasPrefix("kk_kxmini_launch") || $0.hasPrefix("kk_kxmini_async")
        }
        let launch = "kk_kxmini_launch\(launchSuffix)"
        let async = "kk_kxmini_async\(asyncSuffix)"
        #expect(selected == [launch, "\(launch)_with_cont", async, "\(async)_with_cont"])
    }
}

@Suite
struct CoroutineTimeoutDeclarationIdentityTests {
    #if canImport(Testing)
    @Test(arguments: ["withContext", "withTimeout", "withTimeoutOrNull"], [false, true])
    func scopeBlockLaunchRetainsPrefixCaptureAndEntryPointOrder(route: String, captured: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let arena = fixture.kirArena
        let intType = fixture.types.intType
        let mainSymbol = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["main"])
        let blockSymbol = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["block"])
        let captureSymbol = defineSemanticSymbol(in: fixture, kind: .valueParameter, fqName: ["block", "capture"])
        let durationSymbol = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["kotlin", "time", "Duration"])
        let durationType = fixture.types.make(.classType(ClassType(classSymbol: durationSymbol, args: [], nullability: .nonNull)))
        let leading = arena.appendExpr(.intLiteral(10), type: route == "withContext" ? intType : durationType)
        let block = arena.appendExpr(.symbolRef(blockSymbol))
        let capture = arena.appendExpr(.intLiteral(42), type: intType)
        let result = arena.appendTemporary(type: intType)
        let thrown = arena.appendTemporary(type: fixture.types.nullableAnyType)
        let returned = arena.appendExpr(captured ? .symbolRef(captureSymbol) : .intLiteral(7), type: intType)
        let main = KIRFunction(
            symbol: mainSymbol, name: fixture.interner.intern("main"), params: [], returnType: intType,
            body: [
                .constValue(result: leading, value: .intLiteral(10)),
                .constValue(result: block, value: .symbolRef(blockSymbol)),
                .constValue(result: capture, value: .intLiteral(42)),
                .call(callee: fixture.interner.intern(route), arguments: [leading, block] + (captured ? [capture] : []),
                      result: result, canThrow: true, thrownResult: thrown),
                .returnValue(result),
            ], isSuspend: false, isInline: false
        )
        let suspendBlock = KIRFunction(
            symbol: blockSymbol, name: fixture.interner.intern("block"),
            params: captured ? [KIRParameter(symbol: captureSymbol, type: intType)] : [], returnType: intType,
            body: [.constValue(result: returned, value: captured ? .symbolRef(captureSymbol) : .intLiteral(7)), .returnValue(returned)],
            isSuspend: true, isInline: false
        )
        let mainID = arena.appendDecl(.function(main))
        let blockID = arena.appendDecl(.function(suspendBlock))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [mainID, blockID])], arena: arena)
        let ctx = makeKIRContext(moduleName: "ScopeBlockLaunch", interner: fixture.interner, sema: fixture.sema)
        try CoroutineLoweringPass().run(module: module, ctx: ctx)
        #expect(!ctx.diagnostics.hasError)
        let lowered = try #require(arena.function(for: mainSymbol))
        let calls = kirCalls(in: lowered.body)
        func runtime(_ operation: String) -> InternedString {
            LoweringTestRuntime.callee(operation, interner: fixture.interner)
        }
        let operation = route == "withContext" ? "with_context"
            : route == "withTimeout" ? "with_timeout" : "with_timeout_or_null_throwing"
        let launch = try #require(calls.first { $0.callee == runtime(operation) })
        let factory = try #require(calls.first { $0.callee == runtime("coroutine_continuation_new") })
        let slots = calls.filter { $0.callee == runtime("coroutine_launcher_arg_set") }
        try #require(launch.arguments.count == 3)
        #expect(factory.index < launch.index)
        #expect(launch.arguments[2] == factory.result)
        #expect(launch.result == result && launch.canThrow && launch.thrownResult == thrown)
        #expect(slots.count == (captured ? 1 : 0))
        if let slot = slots.first {
            try #require(slot.arguments.count == 3)
            #expect(slot.arguments[0] == factory.result && slot.arguments[2] == capture)
            #expect(arena.expr(slot.arguments[1]) == .intLiteral(0))
            #expect(factory.index < slot.index && slot.index < launch.index)
        }
        guard case let .symbolRef(entry)? = arena.expr(launch.arguments[1]) else {
            Issue.record("Expected a launcher entry point")
            return
        }
        let entryFunction = try #require(arena.function(for: entry))
        #expect(entryFunction.params.count == 1)
        if route == "withContext" {
            #expect(launch.arguments[0] == leading)
        } else {
            let conversion = try #require(calls.first { $0.callee == runtime("duration_inWholeMilliseconds") })
            #expect(conversion.index < factory.index)
            #expect(conversion.arguments == [leading] && conversion.result == launch.arguments[0])
        }
    }
    #endif

    @Test
    func ordinaryFunctionsWithTimeoutPrefixesKeepSelectedCalls() throws {
        let ctx = try kirContext(from: """
        package sample
        fun withTimeout_user(time: Int, block: suspend () -> Int): Int = time + 100
        fun withTimeoutOrNull_user(time: Int, block: suspend () -> Int): Int = time + 200
        fun ordinaryTimeout(): Int {
            val callback: suspend () -> Int = { 7 }
            return withTimeout_user(1, callback)
        }
        fun ordinaryTimeoutOrNull(): Int {
            val callback: suspend () -> Int = { 7 }
            return withTimeoutOrNull_user(2, callback)
        }
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)

        func checkSelectedCalls() throws {
            for (caller, target) in [
                ("ordinaryTimeout", "withTimeout_user"),
                ("ordinaryTimeoutOrNull", "withTimeoutOrNull_user"),
            ] {
                let selected = try #require(sema.symbols.lookup(
                    fqName: ["sample", target].map(ctx.interner.intern)
                ))
                let function = try findKIRFunction(named: caller, in: module, interner: ctx.interner)
                #expect(function.body.contains { instruction in
                    guard case let .call(symbol, _, args, _, _, _, _, _) = instruction else { return false }
                    return symbol == selected && args.count == 2
                })
            }
        }

        try checkSelectedCalls()
        try CoroutineLoweringPass().run(
            module: module,
            ctx: KIRContext(diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema)
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try checkSelectedCalls()
    }
}

@Suite
struct CoroutineCaptureDeclarationTests {
    @Test
    func testUserTimeoutAndContextFunctionsDoNotReceiveFlattenedCaptures() throws {
        let ctx = try kirContext(from: """
        package sample
        fun withContext(marker: Int, block: () -> Int): Int = marker + block()
        fun withTimeout(marker: Int, block: () -> Int): Int = marker + block()
        fun withTimeoutOrNull(marker: Int, block: () -> Int): Int = marker + block()
        fun userContext(x: Int): Int = sample.withContext(1) { x }
        fun userTimeout(x: Int): Int = sample.withTimeout(1) { x }
        fun userTimeoutNull(x: Int): Int = sample.withTimeoutOrNull(1) { x }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        for (function, selectedName) in [
            ("userContext", "withContext"), ("userTimeout", "withTimeout"),
            ("userTimeoutNull", "withTimeoutOrNull"),
        ] {
            let selected = try #require(sema.symbols.lookup(
                fqName: ["sample", selectedName].map(ctx.interner.intern)
            ))
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            let call = try #require(kirCalls(in: body).first { $0.symbol == selected })
            #expect(call.arguments.count == 2)
            #expect(kirCalls(in: body).contains {
                ctx.interner.resolve($0.callee) == "kk_function_create_0"
                    && $0.result == call.arguments.last
            })
        }
    }

}


@Suite
struct LambdaSuspendDeclarationIdentityTests {
    @Test
    func sameNamedOrdinaryCallDoesNotTurnLambdaIntoSuspendFunction() throws {
        let ctx = try kirContext(from: """
        package sample
        fun suspendCoroutineUninterceptedOrReturn(x: Int): Int = x + 1
        fun regularSuspendSpelled(): () -> Int = { suspendCoroutineUninterceptedOrReturn(7) }
        """, emit: .kirDump, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let functions = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }
        let source = try #require(functions.first {
            $0.name == ctx.interner.intern("suspendCoroutineUninterceptedOrReturn")
        })
        let lambda = try #require(functions.first { function in
            function.body.contains { instruction in
                guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                return symbol == source.symbol
            }
        })
        #expect(!lambda.isSuspend)
        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let lowered = try #require(module.arena.function(for: lambda.symbol))
        #expect(!lowered.isSuspend)
        #expect(lowered.body.contains { instruction in
            guard case let .call(symbol, _, args, _, _, _, _, _) = instruction else { return false }
            return symbol == source.symbol && args.count == 1
        })
    }
}
