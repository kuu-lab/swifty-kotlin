#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {
    @Test
    func testRecursiveLocalFunctionForwardsCaptureThroughLambda() throws {
        let ctx = try kirContext(from: [
            """
            fun apply(n: Int, action: (Int) -> Int): Int = action(n)
            fun outer(): Int {
                var total = 0
                val limit = 10
                fun countdown(n: Int): Int {
                    total += 1
                    if (n <= 0) return limit + total
                    return apply(n - 1) { countdown(it) }
                }
                return countdown(5)
            }
            """
        ], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let module = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: module)
        let symbol = try sourceSymbol(named: "countdown", in: ctx)
        let countdown = try #require(functions.first { $0.symbol == symbol })
        #expect(countdown.params.count == 3)
        var callers: Set<SymbolID> = []
        for function in functions {
            for instruction in function.body {
                if case let .call(callee, _, arguments, _, _, _, _, _) = instruction,
                   callee == symbol
                {
                    #expect(arguments.count == countdown.params.count)
                    callers.insert(function.symbol)
                }
            }
        }
        #expect(callers.count == 2, "Both the outer function and nested lambda must forward captures.")
    }
}

extension BuildKIRRegressionTests {
    @Test(arguments: [0, 1, 2])
    func testSiblingLocalFunctionForwardsCalleeCaptures(captureCount: Int) throws {
        let captures = ["a", "b"].prefix(captureCount).map { " + \($0)" }.joined()
        let ctx = try kirContext(from: [
            """
            fun outer(a: Double, b: Double): Double {
                fun within(x: Double, y: Double): Double = x + y\(captures)
                var x = 1.0
                var y = 2.0
                fun rxy(): Double = within(x, y)
                return rxy() + within(x, y)
            }
            """
        ], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let module = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: module)
        let calleeSymbol = try sourceSymbol(named: "within", in: ctx)
        let callerSymbol = try sourceSymbol(named: "rxy", in: ctx)
        let callee = try #require(functions.first { $0.symbol == calleeSymbol })
        #expect(callee.params.count == 2 + captureCount)
        var callers: Set<SymbolID> = []
        for function in functions {
            for instruction in function.body {
                if case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
                   symbol == calleeSymbol
                {
                    #expect(arguments.count == callee.params.count)
                    callers.insert(function.symbol)
                }
            }
        }
        #expect(callers.contains(callerSymbol), "The sibling call must forward the callee's environment.")
        #expect(callers.count == 2, "Both direct and sibling calls must have complete capture arguments.")
    }

    @Test
    func nestedLocalExtensionQualifiedThisCapturesOuterReceivers() throws {
        let ctx = try kirContext(from: """
        fun String.foo(): String {
            fun Int.bar(): String {
                fun Long.baz(): String {
                    return "${this@foo} ${this@bar} ${this@baz}"
                }
                return 0L.baz()
            }
            return 42.bar()
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let module = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: module)
        let barSymbol = try sourceSymbol(named: "bar", in: ctx)
        let bazSymbol = try sourceSymbol(named: "baz", in: ctx)
        let bar = try #require(functions.first { $0.symbol == barSymbol })
        let baz = try #require(functions.first { $0.symbol == bazSymbol })
        #expect(bar.params.count == 2)
        #expect(baz.params.count == 3)
        for function in functions {
            for instruction in function.body {
                if case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
                   symbol == barSymbol
                {
                    #expect(arguments.count == bar.params.count, "The bar call must forward foo's receiver.")
                }
                if case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
                   symbol == bazSymbol
                {
                    #expect(arguments.count == baz.params.count, "The baz call must forward both outer receivers.")
                }
            }
        }
    }
}

extension BuildKIRRegressionTests {
    @Test(arguments: [false, true])
    func testForwardCompanionReadHasLazyGuardBeforeGlobalLoad(separateFiles: Bool) throws {
        let consumer = """
        fun Companion(): Int = 7
        fun collisionControl(): Int = Companion()
        fun catchControl(): Int {
            try { return Failing.value } catch (e: Throwable) { return 8 }
        }
        class Consumer {
            fun value(): Int = Point.NORTH.x
            fun constant(): Int = Point.CONSTANT
        }
        """
        let point = """
        data class Point(val x: Int) {
            companion object {
                const val CONSTANT = 9
                val NORTH = Point(-1)
            }
        }
        object Failing { val value: Int = error("boom") }
        """
        let ctx = try kirContext(from: separateFiles ? [consumer, point] : [consumer + "\n" + point], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let module = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: module)
        let sema = try #require(ctx.sema)
        let pointOwner = try #require(ctx.symbol("Point"))
        let companion = try #require(sema.symbols.companionObjectSymbol(for: pointOwner))
        let failing = try #require(ctx.symbol("Failing"))
        func initializer(of owner: SymbolID, propertyName: String) throws -> SymbolID {
            let property = try #require(sema.symbols.declaredChildren(of: owner).first { symbol in
                guard let info = sema.symbols.symbol(symbol) else { return false }
                return info.kind == .property && info.name == ctx.interner.intern(propertyName)
            })
            let storage = sema.symbols.backingFieldSymbol(for: property) ?? property
            let candidates = functions.filter { function in
                function.body.contains {
                    if case let .storeGlobal(_, symbol) = $0 { return symbol == storage }
                    return false
                } && function.body.contains {
                    if case let .loadGlobal(_, symbol) = $0 { return symbol == owner }
                    return false
                }
            }
            try #require(candidates.count == 1)
            return try #require(candidates.first?.symbol)
        }
        let companionInit = try initializer(of: companion, propertyName: "NORTH")
        let failingInit = try initializer(of: failing, propertyName: "value")
        let valueSymbol = try sourceSymbol(named: "value", in: ctx)
        let value = try #require(functions.first { $0.symbol == valueSymbol })
        let guardIndex = try #require(value.body.firstIndex {
            if case let .call(symbol, _, _, _, _, _, _, _) = $0 {
                return symbol == companionInit
            }
            return false
        })
        let loadIndex = try #require(value.body.firstIndex {
            if case .loadGlobal = $0 { return true }
            return false
        })
        #expect(guardIndex < loadIndex)
        let constantSymbol = try sourceSymbol(named: "constant", in: ctx)
        let constant = try #require(functions.first { $0.symbol == constantSymbol })
        #expect(!constant.body.contains {
            if case .call = $0 { return true }
            if case .virtualCall = $0 { return true }
            return false
        })
        let collisionSymbol = try sourceSymbol(named: "collisionControl", in: ctx)
        let collision = try #require(functions.first { $0.symbol == collisionSymbol })
        let userMarkerSymbol = try sourceSymbol(named: "Companion", in: ctx)
        #expect(collision.body.contains {
            if case let .call(symbol, _, _, _, _, _, _, _) = $0 { return symbol == userMarkerSymbol }
            return false
        })
        let catchSymbol = try sourceSymbol(named: "catchControl", in: ctx)
        let catching = try #require(functions.first { $0.symbol == catchSymbol })
        let thrownSlot = try #require(catching.body.compactMap { instruction -> KIRExprID? in
            if case let .call(symbol, _, _, _, canThrow, thrownResult, _, _) = instruction,
               symbol == failingInit {
                #expect(canThrow)
                return thrownResult
            }
            return nil
        }.first)
        #expect(catching.body.contains {
            if case let .jumpIfNotNull(value, _) = $0 { return value == thrownSlot }
            return false
        })
        for function in [value, constant, collision, catching] {
            for instruction in function.body {
                if case let .call(symbol?, _, _, _, _, _, _, _) = instruction {
                    #expect(functions.contains { $0.symbol == symbol }
                        || ctx.sema?.symbols.externalLinkName(for: symbol) != nil)
                }
            }
        }
    }
}

extension BuildKIRRegressionTests {
    @Test(arguments: [
        "object Derived : Base(transform = { it + \"!\" })",
        "class Derived : Base(transform = { it + \"!\" })",
        "class Derived : Base { constructor() : super(transform = { it + \"!\" }) }",
        "fun make() = object : Base(transform = { it + \"!\" }) {}",
    ])
    func constructorDelegationWithLambdaUsesDefaultStub(declaration: String) throws {
        let source = """
        open class Base(val label: String = "base", val transform: (String) -> String)
        \(declaration)
        """
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError)
        let module = try #require(ctx.kir)
        let delegatesThroughDefault = findAllKIRFunctions(in: module).contains { function in
            let callees = extractCallees(from: function.body, interner: ctx.interner)
            return callees.contains("Base$default")
        }
        #expect(delegatesThroughDefault)
    }

    @Test(arguments: [
        "object Cast : Holder({ value -> value as? String })",
        "class Cast : Holder(f = { value -> value as? String })",
        "class Cast : Holder { constructor() : super({ value -> value as? String }) }",
        "class Cast(f: (Any) -> String?) : Holder(f) { constructor() : this({ value -> value as? String }) }",
        "object Cast : Holder(f = { value -> value as? String }, marker = 9)",
        "object Cast : Holder(f = { value -> value as? String })",
    ])
    func constructorDelegationMaterializesLambdaArguments(declaration: String) throws {
        let source = """
        open class Holder(val marker: Int = 7, val f: (Any) -> String?) {
            constructor(f: (Any) -> String?) : this(7, f)
        }
        \(declaration)
        """
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runToKIR(ctx)
        let module = try #require(ctx.kir)

        let delegatesWithFunctionValue = findAllKIRFunctions(in: module).contains { function in
            for (index, instruction) in function.body.enumerated() {
                guard case let .call(_, _, _, materialized?, _, _, _, _) = instruction,
                      module.arena.callableValueInfo(for: materialized)?.isFunctionValueBox == true
                else { continue }
                if function.body.dropFirst(index + 1).contains(where: { instruction in
                    guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction else { return false }
                    return ["<init>", "Holder$default"].contains(ctx.interner.resolve(callee))
                        && arguments.contains(materialized)
                }) {
                    return true
                }
            }
            return false
        }
        #expect(delegatesWithFunctionValue)
    }

    @Test
    func namedObjectSuperCallWithOmittedDefaultsRoutesThroughDefaultStub() throws {
        let source = """
        open class Base(val x: Int = 7, val y: Int = 8)
        object O : Base()
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        let module = try #require(ctx.kir)

        let delegatesThroughStub = findAllKIRFunctions(in: module).contains { function in
            extractCallees(from: function.body, interner: ctx.interner).contains("Base$default")
        }
        #expect(delegatesThroughStub, "Expected O's super call to use Base$default")
    }

    @Test
    func secondaryConstructorSuperCallToExceptionFactoryCopiesMessage() throws {
        let source = """
        class MyEx : Exception {
            constructor(msg: String) : super(msg)
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        let module = try #require(ctx.kir)

        let ctorCallees = findAllKIRFunctions(in: module)
            .filter { $0.name == ctx.interner.intern("MyEx") }
            .flatMap { extractCallees(from: $0.body, interner: ctx.interner) }
        #expect(!ctorCallees.contains("<init>"), "Got: \(ctorCallees)")
    }

}

extension BuildKIRRegressionTests {
    @Test(arguments: [0, 1, 2, 3, 4, 5, 6, 7], [false, true])
    func inlineCallableMaterializationPreservesOnlyPermittedRawEntries(mode: Int, allowsRaw: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let imported = (mode & 1) != 0
        let suspending = (mode & 2) != 0
        let inlineOnly = (mode & 4) != 0
        let functionType = fixture.types.make(.functionType(FunctionType(
            params: [], returnType: fixture.types.intType, isSuspend: suspending
        )))
        let callback = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["callback"])
        let consumer = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["consumer"],
                                            flags: imported ? [.inlineFunction, .importedLibrary] : [.inlineFunction])
        fixture.symbols.setFunctionSignature(FunctionSignature(
            parameterTypes: [functionType], returnType: fixture.types.intType,
            valueParameterAllowsNonLocalReturn: [allowsRaw]
        ), for: consumer)
        if imported {
            fixture.sema.importedInlineFunctions.markPendingBody(for: consumer)
        }

        let captured = fixture.kirArena.appendExpr(.intLiteral(7), type: fixture.types.intType)
        let closureParameter = KIRParameter(symbol: fixture.driver.ctx.allocateSyntheticGeneratedSymbol(),
                                            type: fixture.types.intType)
        let name = fixture.interner.intern("callback")
        _ = fixture.kirArena.appendDecl(.function(KIRFunction(
            symbol: callback, name: name, params: [closureParameter], returnType: fixture.types.intType,
            body: [.beginBlock, .returnValue(captured), .endBlock],
            isSuspend: suspending, isInline: false, isInlineOnly: inlineOnly
        )))
        let raw = fixture.kirArena.appendExpr(.symbolRef(callback), type: functionType)
        fixture.driver.ctx.registerCallableValue(raw, symbol: callback, callee: name,
                                                 captureArguments: [captured], hasClosureParam: true)
        let expr = appendTypedExpr(.nameRef(name, makeRange()), type: functionType, fixture: fixture)

        var arguments = [raw]
        var instructions: [KIRInstruction] = []
        fixture.driver.callLowerer.materializeSourceBackedFunctionValueArguments(
            chosenCallee: consumer, sourceArgExprs: [expr], sema: fixture.sema,
            arena: fixture.kirArena, interner: fixture.interner, instructions: &instructions, arguments: &arguments
        )
        let value = try #require(arguments.first)
        if allowsRaw || inlineOnly {
            #expect(value == raw)
            #expect(instructions.isEmpty)
        } else {
            #expect(value != raw)
            let info = try #require(fixture.driver.ctx.callableValueInfo(for: value))
            #expect(info.isFunctionValueBox)
            #expect(info.captureArguments == [captured])
            #expect(kirCalls(in: instructions).contains { $0.result == value })
        }
        #expect(fixture.driver.ctx.callableValueInfo(for: raw)?.captureArguments == [captured])
    }

    @Test
    func inlineMemberArgumentsPreserveNonLocalAndLabeledReturns() throws {
        let context = try kirContext(from: """
        class Receiver {
            inline fun call(crossinline other: () -> Int, action: () -> Int): Int = action()
        }
        fun direct(receiver: Receiver): Int {
            receiver.call({ 0 }) { return 11 }
            return -1
        }
        fun safe(receiver: Receiver?): Int {
            receiver?.call(action = { return 12 }, other = { 0 })
            return -1
        }
        fun labeled(receiver: Receiver): Int {
            receiver.call({ 0 }) { return@call 13 }
            return 14
        }
        fun captured(receiver: Receiver, value: Int): Int {
            receiver.call({ 0 }) { return value }
            return -1
        }
        """, includeStdlib: true)
        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors.map(\.message))")
        let module = try #require(context.kir)
        let lambdas = try findKIRLambdaFunctions(in: context)
        let nonLocalLambdas = lambdas.filter { function in
            function.body.contains { instruction in
                if case .nonLocalReturn = instruction { return true }
                return false
            }
        }
        #expect(nonLocalLambdas.count == 3)
        #expect(nonLocalLambdas.allSatisfy { $0.isInlineOnly })
        #expect(lambdas.count == 8)
        #expect(lambdas.filter { !$0.isInlineOnly }.count == 5)
        let nonLocalSymbols = Set(nonLocalLambdas.map(\.symbol))
        let lambdaSymbols = Set(lambdas.map(\.symbol))
        #expect(!findAllKIRFunctions(in: module).contains { function in
            guard !lambdaSymbols.contains(function.symbol) else { return false }
            return function.body.contains { instruction in
                guard case let .call(symbol?, _, _, _, _, _, _, _) = instruction else { return false }
                return nonLocalSymbols.contains(symbol)
            }
        })
    }
}
#endif
