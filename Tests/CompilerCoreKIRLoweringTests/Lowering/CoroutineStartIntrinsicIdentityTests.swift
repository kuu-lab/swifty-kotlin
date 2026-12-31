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
