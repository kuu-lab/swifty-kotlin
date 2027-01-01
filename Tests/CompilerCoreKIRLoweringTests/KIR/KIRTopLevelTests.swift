@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

/// KSP-1274: `rewriteDelegateAccesses` injects the synthesized `get`/`set`
/// accessor calls AFTER try bodies were already throw-wrapped by
/// `appendThrowAwareInstructions`, so accessor calls inside a finally-guard
/// region used to keep `thrownResult: nil` — the thrown value propagated out
/// of the function and a top-level `Delegates.notNull()` read wrapped in
/// try/catch died with KSWIFTK-LINK-0003 instead of reaching the catch.
/// The rewrite now recovers the region's exception slot / type slot /
/// dispatch label and wires the accessor call the same way.
@Suite
struct TopLevelDelegateThrowRoutingTests {
    @Test func finallyGuardRoutingKeepsBoundariesAndOuterJumpPolicy() {
        let fixture = makeKIRDirectLoweringFixture()
        let driver = fixture.driver
        let null = KIRExprID(rawValue: 1)
        let zero = KIRExprID(rawValue: 2)
        let slot = KIRExprID(rawValue: 3)
        let typeSlot = KIRExprID(rawValue: 4)
        let innerSlot = KIRExprID(rawValue: 5)
        let innerTypeSlot = KIRExprID(rawValue: 6)
        let initBlock: [KIRInstruction] = [
            .constValue(result: null, value: .null),
            .constValue(result: zero, value: .intLiteral(0)),
            .copy(from: null, to: slot),
            .copy(from: zero, to: typeSlot),
        ]
        func check(_ body: [KIRInstruction], begin: Int, target: Int32?) {
            let route = driver.resolveGuardRegionThrowContext(body: body, beginIndex: begin)
            #expect(route?.thrownTarget == target)
            #expect(route?.exceptionSlot == (target == nil ? nil : slot))
            #expect(route?.exceptionTypeSlot == (target == nil ? nil : typeSlot))
        }

        // A nested jump cannot provide the outer guard's exception context.
        let nested: [KIRInstruction] = [
            .beginFinallyGuard, .constValue(result: zero, value: .intLiteral(0)),
            .copy(from: zero, to: innerTypeSlot), .jumpIfNotNull(value: innerSlot, target: 9),
            .endFinallyGuard,
        ]
        let guardRegion: [KIRInstruction] = [.beginFinallyGuard] + nested + [.endFinallyGuard]
        for padding in [0, 39, 40] {
            for gap in [0, 7, 8] {
                let prefix = initBlock + Array(repeating: KIRInstruction.nop, count: padding)
                let body = prefix + guardRegion + Array(repeating: KIRInstruction.nop, count: gap) + [.label(77), .label(88)]
                check(body, begin: prefix.count, target: padding < 40 && gap < 8 ? 77 : nil)
            }
        }

        // A barrier between init and guard rejects fallback recovery.
        let barriers: [KIRInstruction] = [
            .label(1), .jump(1), .jumpIfEqual(lhs: zero, rhs: zero, target: 1),
            .jumpIfNotNull(value: slot, target: 1), .beginFinallyGuard, .endFinallyGuard,
            .beginBlock, .endBlock, .returnUnit, .returnValue(slot), .rethrow(value: slot),
        ]
        for barrier in barriers {
            let prefix = initBlock + [barrier, .nop, .nop, .nop]
            check(prefix + guardRegion + [.label(77)], begin: prefix.count, target: nil)
        }

        // An outer in-region jump wins before looking for an end marker or init.
        check([.beginFinallyGuard] + nested + [
            .constValue(result: zero, value: .intLiteral(0)),
            .copy(from: zero, to: typeSlot), .jumpIfNotNull(value: slot, target: 42),
        ], begin: 0, target: 42)
        check([.beginFinallyGuard] + nested, begin: 0, target: nil)
    }

    @Test func testTopLevelDelegateGetInsideTryRoutesThrownToCatchDispatch() throws {
        let source = """
        import kotlin.properties.Delegates
        var late: String by Delegates.notNull()
        fun main() {
            try {
                println(late)
            } catch (e: IllegalStateException) {
                println("caught")
            }
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let diagnosticMessages = ctx.diagnostics.diagnostics.map(\.message)
        #expect(!(ctx.diagnostics.hasError), "top-level delegated read in try should compile: \(diagnosticMessages)")

        let module = try #require(ctx.kir)
        let mainBody = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        _ = try #require(ctx.sema)
        let property = try #require(ctx.symbol("late"))
        let accessor = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)

        var inGuard = false
        var accessorThrownResult: KIRExprID?
        var routedToDispatch = false
        for instruction in mainBody {
            switch instruction {
            case .beginFinallyGuard:
                inGuard = true
            case .endFinallyGuard:
                inGuard = false
            case let .call(symbol, _, _, _, _, thrownResult, _, _) where inGuard:
                if symbol == accessor {
                    accessorThrownResult = thrownResult
                }
            case let .jumpIfNotNull(value, _) where inGuard:
                if value == accessorThrownResult {
                    routedToDispatch = true
                }
            default:
                break
            }
        }
        let slot = try #require(
            accessorThrownResult,
            "expected the synthesized `get` accessor call to carry a thrownResult inside the try region"
        )
        #expect(
            routedToDispatch,
            "the accessor call must be followed by jumpIfNotNull(\(slot)) routing to the catch dispatch"
        )
    }

    @Test func testTopLevelDelegateSetInsideTryRoutesThrownToCatchDispatch() throws {
        let source = """
        import kotlin.properties.Delegates
        var accepted: Int by Delegates.vetoable(0) { _, _, new -> new >= 0 }
        fun main() {
            try {
                accepted = -1
            } catch (e: Throwable) {
                println("caught")
            }
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let diagnosticMessages = ctx.diagnostics.diagnostics.map(\.message)
        #expect(!(ctx.diagnostics.hasError), "top-level delegated write in try should compile: \(diagnosticMessages)")

        let module = try #require(ctx.kir)
        let mainBody = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        _ = try #require(ctx.sema)
        let property = try #require(ctx.symbol("accepted"))
        let accessor = SyntheticSymbolScheme.propertySetterAccessorSymbol(for: property)

        var inGuard = false
        var accessorThrownResult: KIRExprID?
        var routedToDispatch = false
        for instruction in mainBody {
            switch instruction {
            case .beginFinallyGuard:
                inGuard = true
            case .endFinallyGuard:
                inGuard = false
            case let .call(symbol, _, _, _, _, thrownResult, _, _) where inGuard:
                if symbol == accessor {
                    accessorThrownResult = thrownResult
                }
            case let .jumpIfNotNull(value, _) where inGuard:
                if value == accessorThrownResult {
                    routedToDispatch = true
                }
            default:
                break
            }
        }
        let slot = try #require(
            accessorThrownResult,
            "expected the synthesized `set` accessor call to carry a thrownResult inside the try region"
        )
        #expect(
            routedToDispatch,
            "the accessor call must be followed by jumpIfNotNull(\(slot)) routing to the catch dispatch"
        )
    }

    /// Fallback path: the delegated access is the only throwing call in the
    /// region, so no sibling `jumpIfNotNull` exposes the routing — the slots
    /// are recovered from the init block emitted before the guard and the
    /// dispatch label from the first label after the region's end marker.
    @Test func testTopLevelDelegateGetAsOnlyRegionCallStillRoutesThrown() throws {
        let source = """
        import kotlin.properties.Delegates
        var late: String by Delegates.notNull()
        fun main() {
            try {
                val x = late
            } catch (e: IllegalStateException) {
            }
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let mainBody = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        _ = try #require(ctx.sema)
        let property = try #require(ctx.symbol("late"))
        let accessor = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)

        var inGuard = false
        var accessorThrownResult: KIRExprID?
        var routedToDispatch = false
        for instruction in mainBody {
            switch instruction {
            case .beginFinallyGuard:
                inGuard = true
            case .endFinallyGuard:
                inGuard = false
            case let .call(symbol, _, _, _, _, thrownResult, _, _) where inGuard:
                if symbol == accessor {
                    accessorThrownResult = thrownResult
                }
            case let .jumpIfNotNull(value, _) where inGuard:
                if value == accessorThrownResult {
                    routedToDispatch = true
                }
            default:
                break
            }
        }
        let slot = try #require(
            accessorThrownResult,
            "expected the synthesized `get` accessor call to carry a thrownResult even without a wired sibling"
        )
        #expect(
            routedToDispatch,
            "the accessor call must be followed by jumpIfNotNull(\(slot)) routing to the catch dispatch"
        )
    }
}

/// BUG-165: top-level property initializers are lowered under their own
/// function scopes (each restarting label allocation at 10000) and then
/// spliced into `main`.  Duplicated labels made codegen fold unrelated basic
/// blocks together, emitting instructions after a terminator and crashing
/// LLVM.
@Suite
struct TopLevelInitializerLabelKIRTests {
    private func mainLabelIDs(in source: String) throws -> [Int32] {
        var labels: [Int32] = []
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runToKIR(ctx)
        #expect(!(ctx.diagnostics.hasError),
                "source should compile without errors: \(ctx.diagnostics.diagnostics.map(\.message))")
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        labels = body.compactMap { instruction in
            if case let .label(id) = instruction { return id }
            return nil
        }
        return labels
    }

    @Test func testBranchingTopLevelInitializersGetDistinctLabels() throws {
        let source = """
        val a = if (1 > 2) 1 else 2
        val b = if (1 < 2) 3 else 4

        fun main() {
            println(a)
            println(b)
        }
        """

        let labels = try mainLabelIDs(in: source)
        #expect(labels.count == Set(labels).count,
                "top-level `if` initializers must not reuse each other's labels: \(labels)")
    }

    @Test func testTopLevelInitializerLabelsDoNotCollideWithMainBody() throws {
        let source = """
        val a = if (1 > 2) 1 else 2
        var b = when {
            a > 1 -> 10
            else -> 20
        }

        fun main() {
            if (a > 1) {
                b = b + 1
            } else {
                b = b - 1
            }
            for (i in 0 until 3) {
                b = b + i
            }
            println(b)
        }
        """

        let labels = try mainLabelIDs(in: source)
        #expect(labels.count == Set(labels).count,
                "injected initializer labels must not alias `main`'s own labels: \(labels)")
    }
}

@Suite
struct TopLevelStartupIsolationTests {
    private func context(entry: String? = nil, emit: EmitMode = .kirDump) -> CompilationContext {
        let base = makeContextFromSources([
            """
            val seed = if (1 < 2) 7 else 9
            fun main() {}
            class Owner { fun main() {} }
            fun container() { fun main() {}; main() }
            """,
            """
            package helpers
            fun main() {}
            """,
        ], includeStdlib: true)
        var options = base.options
        options.entryPointFQName = entry
        options.emit = emit
        return CompilationContext(options: options, sourceManager: base.sourceManager,
                                  diagnostics: base.diagnostics, interner: base.interner)
    }

    @Test(arguments: [nil, "helpers.main"] as [String?])
    func startupBelongsOnlyToSelectedFileLevelEntry(entry: String?) throws {
        let ctx = context(entry: entry)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let flags = sema.symbols.allSymbols().filter {
            ctx.interner.resolve($0.name) == "$startupInitialized"
        }
        let flag = try #require(flags.first)
        #expect(flags.count == 1)
        #expect(flag.visibility == .private && flag.flags == [.synthetic])
        let functions = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }
        let initializedFunctions = functions.filter { function in
            function.body.contains { instruction in
                if case let .storeGlobal(_, symbol) = instruction { return symbol == flag.id }
                return false
            }
        }
        #expect(initializedFunctions.count == 1)
        let selected = try #require(initializedFunctions.first)
        #expect(sema.symbols.symbol(selected.symbol)?.fqName.map(ctx.interner.resolve).joined(separator: ".")
                == (entry ?? "main"))
        let labels = selected.body.compactMap { instruction -> Int32? in
            if case let .label(label) = instruction { return label }
            return nil
        }
        #expect(labels.count == Set(labels).count)
    }

    @Test
    func libraryMainIsAnOrdinaryFunction() throws {
        let ctx = context(emit: .library)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        #expect(!sema.symbols.allSymbols().contains {
            ctx.interner.resolve($0.name) == "$startupInitialized"
        })
        let functions = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }
        #expect(functions.contains {
            ctx.interner.resolve($0.name).hasPrefix("__kk_library_top_level_init_")
        })
        for function in functions where ctx.interner.resolve(function.name) == "main" {
            #expect(!function.body.contains { instruction in
                if case .storeGlobal = instruction { return true }
                return false
            })
        }
    }
}

@Suite
struct HiddenObjectLibraryInitializationTests {
    private func libraryKIR(visibility: String) throws -> (CompilationContext, [KIRFunction]) {
        let base = makeContextFromSources([
            """
            package privateinit
            \(visibility)object Hidden
            fun hiddenValue(): Any = Hidden
            """,
        ], includeStdlib: true)
        var options = base.options
        options.emit = .library
        let ctx = CompilationContext(options: options, sourceManager: base.sourceManager,
                                     diagnostics: base.diagnostics, interner: base.interner)
        try runToLowering(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let functions = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }
        return (ctx, functions)
    }

    private func callees(of function: KIRFunction, in ctx: CompilationContext) -> [String] {
        function.body.compactMap { instruction in
            if case let .call(_, callee, _, _, _, _, _, _) = instruction { return ctx.interner.resolve(callee) }
            return nil
        }
    }

    @Test
    func privateObjectEagerInitRunsFromLibraryEntryPoint() throws {
        let (ctx, functions) = try libraryKIR(visibility: "private ")
        let libraryInit = try #require(functions.first {
            ctx.interner.resolve($0.name).hasPrefix("__kk_library_top_level_init_")
        })
        #expect(callees(of: libraryInit, in: ctx).contains { $0.hasPrefix("__object_init_") })
    }
}
