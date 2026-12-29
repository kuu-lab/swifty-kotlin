@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct CompanionCompoundAssignTests {
    @Test(arguments: ["Companion", "Registry"])
    func inferredCollectionUsesPlusAssignInEveryContext(companionName: String) throws {
        let ctx = try kirContext(from: """
        class C {
            init { log += "i" }
            fun f() { log += "f" }
            companion object \(companionName) {
                val log = mutableListOf<String>()
                init { log += "ci" }
                fun g() { log += "g" }
            }
        }
        fun mutate() {
            C.log += "top"
            C.\(companionName).log += "explicit"
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let assignments = ast.arena.exprs.indices.filter { index in
            switch ast.arena.exprs[index] {
            case let .compoundAssign(_, name, _, _), let .memberCompoundAssign(_, _, name, _, _):
                name == ctx.interner.intern("log")
            default: false
            }
        }
        #expect(assignments.count == 6)
        for index in assignments {
            let binding = try #require(sema.bindings.callBinding(for: ExprID(rawValue: Int32(index))))
            #expect(sema.symbols.symbol(binding.chosenCallee)?.name == ctx.interner.intern("plusAssign"))
            #expect(sema.symbols.functionSignature(for: binding.chosenCallee)?.returnType == sema.types.unitType)
        }
        let module = try #require(ctx.kir)
        let property = try #require(sema.symbols.lookup(fqName: [
            ctx.interner.intern("C"), ctx.interner.intern(companionName), ctx.interner.intern("log"),
        ]))
        let companion = try #require(sema.symbols.lookup(fqName: [
            ctx.interner.intern("C"), ctx.interner.intern(companionName),
        ]))
        let guardName = "__companion_lazy_init_\(companion.rawValue)"
        for name in ["C", "f", "g", "mutate"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let loadIndex = try #require(body.firstIndex {
                if case let .loadGlobal(_, symbol) = $0 { symbol == property } else { false }
            })
            let guardIndex = try #require(body.firstIndex {
                if case let .call(_, callee, _, _, _, _, _, _) = $0 {
                    ctx.interner.resolve(callee) == guardName
                } else { false }
            })
            #expect(guardIndex < loadIndex)
            #expect(!body.contains { if case let .storeGlobal(_, symbol) = $0 { symbol == property } else { false } })
            #expect(!body.contains {
                if case let .copy(_, target) = $0,
                   case let .symbolRef(symbol) = module.arena.expr(target)
                { symbol == property } else { false }
            })
        }
    }

    @Test
    func valWithOnlyBinaryOperatorStillCannotBeReassigned() throws {
        let ctx = try semaContext(from: """
        class C {
            companion object {
                val log = listOf(1)
                init { log += 4 }
                fun g() { log += 5 }
            }
            fun f() { log += 2 }
        }
        fun mutate() { C.log += 3 }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0014", atLeast: true)], includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 4)
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0014" })
    }

    @Test
    func classQualifierDoesNotSelectInstancePropertyOrBypassVisibility() throws {
        let ctx = try semaContext(from: """
        class C {
            val item = mutableListOf<Int>()
            companion object { private val log = mutableListOf<Int>() }
        }
        fun mutate() {
            C.item += 1
            C.log += 2
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0022", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0022" })
        #expect(ctx.diagnostics.diagnostics.contains { $0.message.contains("private") })
    }

    @Test
    func localAndInstancePropertiesShadowCompanionProperty() throws {
        let ctx = try semaContext(from: """
        class C {
            val log = mutableListOf<Int>()
            companion object { val log = mutableListOf<String>() }
            fun member() { log += 1 }
            fun local() {
                val log = mutableListOf<Boolean>()
                log += true
            }
        }
        fun mutate(c: C) {
            c.log += 2
            C.log += "companion"
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func companionAndClassInferredMembersCanDependOnEachOther() throws {
        let ctx = try semaContext(from: """
        class C {
            val item = mutableListOf<String>()
            fun size() = log.size
            companion object {
                val log = mutableListOf<String>()
                fun copy(c: C) { log += c.item }
                fun count(c: C) = c.size()
                init { log += "init" }
            }
        }
        fun use(c: C): Int = C.count(c)
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct ExtensionPropertyCompoundAssignTests {
    @Test
    func testCachedPostfixValueSurvivesASTSnapshot() throws {
        let source = """
        class Box { var x: Int = 0 }
        var Box.y: Int
            get() = x
            set(v) { x = v }
        fun mutate(b: Box): Int = b.y++
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let ast = try #require(ctx.ast)
        let sourceFile = try #require(ctx.sourceManager.fileIDs().first {
            String(decoding: ctx.sourceManager.contents(of: $0), as: UTF8.self) == source
        })
        let snapshot = ast.arena.snapshot()
        let userCachedValues = snapshot.incrementDecrementCachedValues.filter {
            ast.arena.exprRange($0.key)?.start.file == sourceFile
        }
        #expect(userCachedValues.count == 1)
        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(ASTArenaSnapshot.self, from: data)
        let arena = ASTArena(snapshot: decoded)
        for (expression, cachedValue) in userCachedValues {
            #expect(arena.isIncrementDecrement(expression))
            #expect(arena.incrementDecrementCachedValue(for: expression) == cachedValue)
        }
    }

    @Test
    func testExtensionPropertyCompoundAssignUsesRegisteredAccessors() throws {
        let ctx = try kirContext(from: """
        class Box { var x: Int = 0 }
        var Box.y: Int
            get() = x
            set(v) { x = v }
        fun mutate(b: Box) {
            b.y += 2
            b.y -= 1
            b.y *= 3
            b.y /= 2
            b.y %= 5
            b.y++
            ++b.y
            b.y--
            --b.y
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let property = try #require(sema.symbols.lookupByShortName(ctx.interner.intern("y")).first {
            sema.symbols.extensionPropertyReceiverType(for: $0) != nil
        })
        let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
        let setter = try #require(sema.symbols.extensionPropertySetterAccessor(for: property))
        let body = try findKIRFunctionBody(named: "mutate", in: module, interner: ctx.interner)
        let accessorCalls = body.compactMap { instruction -> SymbolID? in
            guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction else { return nil }
            if symbol == getter {
                #expect(arguments.count == 1)
                return getter
            }
            if symbol == setter {
                #expect(arguments.count == 2)
                return setter
            }
            return nil
        }
        let expectedAccessorCalls = Array(repeating: [getter, setter], count: 6).flatMap { $0 }
            + [getter, setter, getter]
            + [getter, setter]
            + [getter, setter, getter]
        #expect(accessorCalls == expectedAccessorCalls)
        #expect(kirCalls(to: .arrayGetInbounds, in: body, interner: ctx.interner).isEmpty)
        #expect(kirCalls(to: .arraySet, in: body, interner: ctx.interner).isEmpty)
    }

    @Test(arguments: ["b.y += 1", "b.y++", "++b.y", "b.y--", "--b.y"])
    func testReadOnlyExtensionPropertyCannotBeReassigned(operation: String) throws {
        let ctx = makeContextFromSource("""
        class Box { val x: Int = 0 }
        val Box.y: Int get() = x
        fun mutate(b: Box) { \(operation) }
        """, includeStdlib: true)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0014" })
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0022" })
    }

    @Test
    func testReadOnlyExtensionPropertyPlusAssignDoesNotCallSetter() throws {
        let ctx = try kirContext(from: """
        class Accumulator {
            var n: Int = 0
            operator fun plusAssign(x: Int) { n += x }
        }
        class Box(val item: Accumulator)
        val Box.y: Accumulator get() = item
        fun mutate(b: Box) { b.y += 3 }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "mutate", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(callees.contains("get"))
        #expect(callees.contains("plusAssign"))
        #expect(!callees.contains("set"))
    }
}

@Suite
struct IODeferredValCaptureTests {
    @Test
    func ordinaryDeferredValStillUsesBranchAssignments() throws {
        let ctx = try loweringContext(
            from: """
        fun choose(flag: Boolean): Int {
            val result: Int
            if (flag) result = 1 else result = 2
            return result
        }
        """,
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let failures = KIRVerifier.verify(module: module, symbols: ctx.sema?.symbols, interner: ctx.interner)
        #expect(failures.isEmpty)
    }

    @Test
    func seedDoesNotAuthorizeReadsWithoutDefiniteAssignment() throws {
        let kinds = ["UNKNOWN", "AT_MOST_ONCE", "EXACTLY_ONCE"]
        let sources = kinds.enumerated().map { index, kind in
            """
            package refused\(index)
            import kotlin.contracts.*
            @OptIn(ExperimentalContracts::class)
            inline fun invoke(block: () -> Unit) {
                contract { callsInPlace(block, InvocationKind.\(kind)) }
                block()
            }
            fun bad(): Int {
                val value: Int
                invoke { \(kind == "EXACTLY_ONCE" ? "val before = value; " : "")value = 1 }
                return value
            }
            """
        }
        TestStdlibCache.shared.prepare()
        let library = try #require(CompilerOptions.defaultStdlibLibraryPath)
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(
                inputs: paths, includeStdlib: true, stdlibLibraryPath: library, allowDefaultStdlibLibrary: false
            )
            try runSema(ctx)
            for path in paths {
                #expect(diagnosticsForPath(path, in: ctx).contains { $0.code == "KSWIFTK-SEMA-0031" })
            }
        }
    }

    @Test
    func inPlaceCallbacksCaptureDefinedPrimitiveReferenceAndNestedCells() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        let source = root.appendingPathComponent("Tests/SharedFixtures/Kotlin/kotlinx_io_unsafe_deferred_val_capture.kt")
        let library: String?
        TestStdlibCache.shared.prepare()
        library = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let ctx = makeCompilationContext(
            inputs: [source.path], includeStdlib: true, stdlibLibraryPath: library, allowDefaultStdlibLibrary: false
        )
        #expect(ctx.options.includeStdlib == false)
        try runToLowering(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let failures = KIRVerifier.verify(module: module, symbols: ctx.sema?.symbols, interner: ctx.interner)
        #expect(failures.isEmpty, "\(failures)")
    }
}

/// KSP-652: `ClosedRange.endInclusive` reads on concrete ranges used to fall through the range
/// property lowering (only the legacy `end` alias was mapped), so KIR emitted a call to a bare
/// `endInclusive` symbol and linking failed with `undefined reference to 'endInclusive'`.
@Suite
struct RangeEndInclusiveLoweringTests {
    @Test(arguments: ["Double", "Float"])
    func testFloatingPointRangeParameterUsesRuntimeProbeAndInterfaceGetter(element: String) throws {
        let ctx = try kirContext(from: """
        fun bounds(range: ClosedFloatingPointRange<\(element)>): \(element) = range.endInclusive - range.start
        """, includeStdlib: true)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "bounds", in: module, interner: ctx.interner)
        let calls = kirCalls(in: body)
        let endpointProbes = kirCalls(to: .floatingRangeEndpoint, in: body, interner: ctx.interner)
        #expect(endpointProbes.count == 2)
        #expect(endpointProbes.allSatisfy { probe in
            body.contains { instruction in
                if case let .copy(from, _) = instruction { return from == probe.result }
                return false
            }
        })
        let getterDispatches = body.compactMap { instruction -> KIRDispatchKind? in
            guard case let .virtualCall(_, _, _, _, _, _, _, dispatch) = instruction else { return nil }
            return dispatch
        }
        #expect(getterDispatches.count == 2)
        #expect(getterDispatches.allSatisfy {
            if case .itableDynamic = $0 { return true }
            return false
        })
        #expect(!calls.contains { $0.callee == ctx.interner.intern("endInclusive") })
    }

    private func loweredCalls(in source: String, function: String) throws -> (StringInterner, [KIRCallSite]) {
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runToKIR(ctx)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
        return (ctx.interner, kirCalls(in: body))
    }

    @Test func testIntRangeEndInclusiveLowersToRuntimeGetter() throws {
        let (interner, calls) = try loweredCalls(
            in: """
            fun bounds(): Int {
                val range = 1..5
                return range.endInclusive - range.start
            }
            """,
            function: "bounds"
        )
        #expect(!calls.contains { $0.callee == interner.intern("endInclusive") }, "endInclusive must not be emitted as a bare callee, got: \(calls)")
    }

    @Test func testLongRangeEndInclusiveLowersToTypedRuntimeGetter() throws {
        let (interner, calls) = try loweredCalls(
            in: """
            fun bounds(): Long {
                val range = 1L..5L
                return range.endInclusive - range.start
            }
            """,
            function: "bounds"
        )
        #expect(!calls.contains { $0.callee == interner.intern("endInclusive") }, "endInclusive must not be emitted as a bare callee, got: \(calls)")
    }

    @Test func testFloatingPointRangeBoundsUseTypedRuntimeGetters() throws {
        for (type, suffix) in [("Double", ""), ("Float", "f")] {
            let (interner, calls) = try loweredCalls(
                in: """
                fun bounds(): \(type) {
                    val range = -1.25\(suffix)..2.5\(suffix)
                    val start: \(type) = range.start
                    val end: \(type) = range.endInclusive
                    return end - start
                }
                """,
                function: "bounds"
            )
            #expect(!calls.contains { $0.callee == KIRRuntimeFunction.rangeFirst.name(in: interner) })
            #expect(!calls.contains { $0.callee == KIRRuntimeFunction.rangeLast.name(in: interner) })
        }
    }
}

@Suite
struct AtomicfuParkingClosureAdapterTests {
    @Test(arguments: [0, 1, 2])
    func factoryHasEnvironmentAndSeparateThrownChannel(captureCount: Int) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let functionType = fixture.types.make(.functionType(FunctionType(
            params: [], returnType: fixture.types.anyType,
            isSuspend: false, nullability: .nonNull
        )))
        let source = appendTypedExpr(.nameRef(fixture.interner.intern("factory"), makeRange()),
            type: functionType, fixture: fixture)
        let callable = fixture.kirArena.appendTemporary(type: functionType)
        let factory = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["pkg", "factory"])
        let captures = (0..<captureCount).map { _ in
            fixture.kirArena.appendTemporary(type: fixture.types.anyType)
        }
        let thrown = fixture.kirArena.appendTemporary(type: fixture.types.nullableAnyType)
        _ = fixture.kirArena.appendDecl(.function(KIRFunction(
            symbol: factory, name: fixture.interner.intern("factory"),
            params: captures.map { _ in KIRParameter(
                symbol: fixture.driver.ctx.allocateSyntheticGeneratedSymbol(), type: fixture.types.anyType) },
            returnType: fixture.types.anyType, body: [.beginBlock, .rethrow(value: thrown), .endBlock],
            isSuspend: false, isInline: false
        )))
        fixture.driver.ctx.registerCallableValue(callable, symbol: factory,
            callee: fixture.interner.intern("factory"), captureArguments: captures, hasClosureParam: false)
        let bridge = defineSemanticSymbol(in: fixture, kind: .function,
            fqName: ["kotlinx", "atomicfu", "locks", "atomicfuCurrentParkingHandle"])
        fixture.symbols.setExternalLinkName("__kk_atomicfu_current_parking_handle", for: bridge)
        var instructions: [KIRInstruction] = []
        let expanded = fixture.driver.callLowerer.appendClosureArgumentsIfNeeded(
            [callable], originalArgs: [CallArgument(expr: source)], chosenCallee: bridge,
            sema: fixture.sema, arena: fixture.kirArena, interner: fixture.interner,
            instructions: &instructions)
        #expect(expanded.count == 2)
        guard case let .symbolRef(adapterSymbol)? = fixture.kirArena.expr(expanded[0]) else {
            Issue.record("Expected actual closure-thunk adapter pointer")
            return
        }
        #expect(adapterSymbol != factory)
        let adapter = try #require(fixture.kirArena.function(for: adapterSymbol))
        #expect(adapter.params.count == 1)
        #expect(adapter.params[0].type == fixture.types.intType)
        #expect(adapter.returnType == fixture.types.anyType)
        let call = try #require(kirCalls(in: adapter.body).first { $0.symbol == factory })
        #expect(call.arguments.count == captureCount)
        #expect(call.canThrow)
        #expect(call.thrownResult != nil)
        #expect(adapter.body.contains { if case .rethrow = $0 { return true }; return false })
    }

    @Test func ordinaryHomonymAndNearMatchDoNotExpand() {
        let fixture = makeKIRDirectLoweringFixture()
        let source = appendTypedExpr(.intLiteral(0, makeRange()), type: fixture.types.anyType, fixture: fixture)
        let value = fixture.kirArena.appendTemporary(type: fixture.types.anyType)
        for link in [nil, "__kk_atomicfu_current_parking_handle_other"] as [String?] {
            let ordinary = defineSemanticSymbol(in: fixture, kind: .function,
                fqName: ["user", link == nil ? "atomicfuCurrentParkingHandle" : "nearMatch"])
            if let link { fixture.symbols.setExternalLinkName(link, for: ordinary) }
            var instructions: [KIRInstruction] = []
            let result = fixture.driver.callLowerer.appendClosureArgumentsIfNeeded(
                [value], originalArgs: [CallArgument(expr: source)], chosenCallee: ordinary,
                sema: fixture.sema, arena: fixture.kirArena, interner: fixture.interner,
                instructions: &instructions)
            #expect(result == [value])
            #expect(instructions.isEmpty)
        }
    }
}

@Suite
struct IndexedOperandLoweringTests {
    @Test(arguments: [false, true])
    func indexedOperandLowersBeforeInvokingFreezePolicy(freezes: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let operand = appendTypedExpr(
            .intLiteral(19, makeRange()), type: fixture.types.intType, fixture: fixture
        )
        let expressionCount = fixture.kirArena.expressions.count
        var policyInvocations = 0
        var instructions: [KIRInstruction] = []
        let lowered = fixture.driver.callLowerer.lowerIndexedOperand(
            operand, ast: fixture.ast, sema: fixture.sema, arena: fixture.kirArena,
            interner: fixture.interner, propertyConstantInitializers: [:], instructions: &instructions
        ) {
            policyInvocations += 1
            #expect(fixture.kirArena.expressions.count == expressionCount + 1)
            #expect(fixture.kirArena.expressions.last == .intLiteral(19))
            return freezes
        }
        #expect(policyInvocations == 1)
        guard case let .constValue(raw, .intLiteral(19))? = instructions.first else {
            Issue.record("Expected the raw operand to be emitted before its freeze")
            return
        }
        if freezes {
            #expect(instructions == [
                .constValue(result: raw, value: .intLiteral(19)),
                .copy(from: raw, to: lowered),
            ])
            #expect(lowered != raw)
        } else {
            #expect(instructions == [.constValue(result: raw, value: .intLiteral(19))])
            #expect(lowered == raw)
        }
        #expect(fixture.kirArena.exprType(lowered) == fixture.types.intType)
    }
}
