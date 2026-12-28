#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {
    @Test
    func nonSpreadVarargBoxingUsesAnyTypeAndSkipsSpreadOrUntypedValues() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let arena = fixture.kirArena
        let value = arena.appendTemporary(type: fixture.types.intType)
        let spread = arena.appendTemporary(type: fixture.types.intType)
        let untyped = arena.appendExpr(.intLiteral(0), type: nil)
        var arguments = [value, spread, untyped]
        var instructions: [KIRInstruction] = []
        fixture.driver.callSupportLowerer.boxNonSpreadVarargArguments(
            [0, 1, 2], in: &arguments, elementType: fixture.types.anyType, spreadFlags: [false, true, false],
            sema: fixture.sema, arena: arena, interner: fixture.interner, instructions: &instructions
        )
        let call = try #require(kirCalls(in: instructions).first)
        #expect(kirCalls(in: instructions).count == 1 && call.arguments == [value])
        #expect(call.result == arguments[0] && arena.exprType(arguments[0]) == fixture.types.anyType)
        #expect(arguments[1] == spread && arguments[2] == untyped)
    }

    @Test
    func emptyAndNonEmptyVarargArgumentsDoNotBecomeLists() throws {
        let source = """
        fun count(vararg xs: Int) = xs.size
        fun probe(): Int = count()
        fun probeNonEmpty(): Int = count(1, 2)
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        let module = try #require(ctx.kir)

        for name in ["probe", "probeNonEmpty"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let callees = extractCallees(from: body, interner: ctx.interner)
            #expect(!callees.contains(runtimeCallee(.arrayToList)), "Expected \(name) not to listify its vararg, got: \(callees)")
        }
    }

    @Test
    func localFunctionDefaultsGenerateStubThatForwardsCaptures() throws {
        let source = """
        fun probe(): Int {
            val base = 100
            fun addBase(x: Int, extra: Int = 1): Int = base + x + extra
            return addBase(5)
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        let module = try #require(ctx.kir)

        let original = try findKIRFunction(named: "addBase", in: module, interner: ctx.interner)
        let stub = try #require(findAllKIRFunctions(in: module).first {
            $0.symbol == SyntheticSymbolScheme.defaultStubSymbol(for: original.symbol)
        })
        #expect(stub.params.count == 4, "Got: \(stub.params.count)")
        #expect(original.params.count == 3, "Got: \(original.params.count)")

        let body = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
        #expect(body.contains { instruction in
            guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
            return symbol == stub.symbol
        })
    }

    @Test
    func localFunctionCallableReferenceDefaultsUseAdapterCaptures() throws {
        let source = """
        fun call(f: (Int, Int) -> Int): Int = f(1, 2)
        fun probe(): Int {
            var prefix = 10
            fun local(x: Int, y: Int = 20, z: Int = 30) = prefix + x + y + z
            return call(::local)
        }
        """
        let ctx = try loweringContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics.map(\.message))")

        let module = try #require(ctx.kir)
        let local = try findKIRFunction(named: "local", in: module, interner: ctx.interner)
        let stubSymbol = SyntheticSymbolScheme.defaultStubSymbol(for: local.symbol)
        let stub = try #require(findAllKIRFunctions(in: module).first { $0.symbol == stubSymbol })
        let adapterCalls = findAllKIRFunctions(in: module).flatMap { function in
            function.body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
                      symbol == stubSymbol
                else {
                    return nil
                }
                return arguments
            }
        }
        #expect(adapterCalls.count == 1)
        #expect(adapterCalls.first?.count == stub.params.count)
    }

    @Test
    func secondaryConstructorThisDelegationRoutesThroughDefaultStub() throws {
        let source = """
        class Ctor(val a: Int, val b: String = "b$a") {
            constructor(s: String) : this(s.length)
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        let module = try #require(ctx.kir)

        let constructors = findAllKIRFunctions(in: module).filter { $0.name == ctx.interner.intern("Ctor") }
        let stubs = Set(constructors.map { SyntheticSymbolScheme.defaultStubSymbol(for: $0.symbol) })
        let delegatesThroughStub = constructors.contains { function in
            function.body.contains { instruction in
                guard case let .call(symbol?, _, _, _, _, _, _, _) = instruction else { return false }
                return stubs.contains(symbol)
            }
        }
        #expect(delegatesThroughStub, "Expected the secondary constructor to call Ctor$default")
    }

    @Test
    func superConstructorCallWithOmittedDefaultRoutesThroughDefaultStub() throws {
        let source = """
        open class Base(val p: Int, val q: String = "q$p")
        class Derived : Base(3)
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        let module = try #require(ctx.kir)

        let base = try findKIRFunction(named: "Base", in: module, interner: ctx.interner)
        let stubSymbol = SyntheticSymbolScheme.defaultStubSymbol(for: base.symbol)
        let derived = try findKIRFunction(named: "Derived", in: module, interner: ctx.interner)
        let delegatesThroughStub = derived.body.contains { instruction in
            guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
            return symbol == stubSymbol
        }
        #expect(delegatesThroughStub, "Expected Derived's super call to use Base$default")
    }

    @Test(arguments: [
        "class Writer { fun write(value: Unit = run { args = Args(null) }) {} }; Writer().write()",
        "class Writer(value: Unit = run { args = Args(null) }); Writer()",
        "class Writer { constructor(value: Unit = kotlin.run { args = Args(null) }) {} }; Writer()",
    ])
    func localClassDefaultStubRestoresCapturedCell(_ declaration: String) throws {
        let source = KotlinSourceFixtures.localNamedNominalTypingSource(declaration: declaration)
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics.map(\.message))")
        let module = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: module)
        let originals = functions.filter {
            $0.name == ctx.interner.intern("write") || $0.name == ctx.interner.intern("Writer")
        }
        let stubSymbols = Set(originals.map { SyntheticSymbolScheme.defaultStubSymbol(for: $0.symbol) })
        let stub = try #require(functions.first { stubSymbols.contains($0.symbol) })
        #expect(stub.params.count == 3, "Expected receiver, value, and mask parameters")
        let sema = try #require(ctx.sema)
        let receiver = try #require(stub.params.first)
        let loads = stub.body.compactMap { instruction -> KIRExprID? in
            guard case let .call(_, _, arguments, result?, _, _, _, _) = instruction,
                  let operand = arguments.first,
                  resolveForwardedSymbolRef(operand, in: stub.body, module: module) == receiver.symbol,
                  module.arena.exprType(result) == sema.types.anyType
            else { return nil }
            return result
        }
        #expect(loads.count == 1, "Expected the captured mutable cell to be restored from the receiver")
    }
}

extension BuildKIRRegressionTests {
    @Test
    func inheritedConcreteMemberUsesInterfaceDefaultStub() throws {
        let source = """
        interface Api { fun label(value: String = "ok"): String }
        open class Impl { fun label(value: String): String = value }
        class Leaf : Impl(), Api
        fun probe(): String = Leaf().label()
        """
        let path = "/tmp/inherited-interface-default-kir.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let owner = try #require(sema.symbols.lookupAll(fqName: ["Api", "label"].map(ctx.interner.intern)).first)
        let implementation = try #require(sema.symbols.lookupAll(fqName: ["Impl", "label"].map(ctx.interner.intern)).first)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
        #expect(body.contains { instruction in
            guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
            return symbol == SyntheticSymbolScheme.defaultStubSymbol(for: owner)
        })
        #expect(!findAllKIRFunctions(in: module).contains {
            $0.symbol == SyntheticSymbolScheme.defaultStubSymbol(for: implementation)
        })
    }

    @Test
    func classOverrideOmittedArgumentRoutesThroughBaseStubOnly() throws {
        let source = KotlinSourceFixtures.classOverrideInheritedDefaultArgument
        let ctx = try kirContext(from: source, includeStdlib: true)
        let module = try #require(ctx.kir)

        let functions = findAllKIRFunctions(in: module)
        let stubSymbols = Set(functions.filter { $0.name == ctx.interner.intern("f") }
            .map { SyntheticSymbolScheme.defaultStubSymbol(for: $0.symbol) })
        let defaultStubs = functions.filter { stubSymbols.contains($0.symbol) }
        #expect(defaultStubs.count == 1, "Expected exactly one f$default stub (owned by A.f), got: \(defaultStubs.count)")

        let sema = try #require(ctx.sema)
        let aF = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("A"), ctx.interner.intern("f")]).first)
        if let stub = defaultStubs.first {
            #expect(stub.symbol == SyntheticSymbolScheme.defaultStubSymbol(for: aF))
        }

        let body = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
        let baseStub = SyntheticSymbolScheme.defaultStubSymbol(for: aF)
        #expect(body.contains { instruction in
            guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
            return symbol == baseStub
        }, "Expected probe() to call the base declaration's default stub")
    }

    @Test
    func interfaceOverrideOmittedArgumentGetsADefaultStub() throws {
        let source = KotlinSourceFixtures.interfaceOverrideInheritedDefaultArgument
        let ctx = try kirContext(from: source, includeStdlib: true)
        let module = try #require(ctx.kir)

        let functions = findAllKIRFunctions(in: module)
        let stubSymbols = Set(functions.filter { $0.name == ctx.interner.intern("m") }
            .map { SyntheticSymbolScheme.defaultStubSymbol(for: $0.symbol) })
        let defaultStubs = functions.filter { stubSymbols.contains($0.symbol) }
        #expect(defaultStubs.count == 1, "Expected exactly one m$default stub (owned by I.m), got: \(defaultStubs.count)")

        let body = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
        let stub = try #require(defaultStubs.first)
        #expect(body.contains { instruction in
            guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
            return symbol == stub.symbol
        })
    }
}

extension BuildKIRRegressionTests {
    @Test
    func testLocalFunctionVarargBodyAndKIRParameterTypes() throws {
        let source = """
        fun sinkInts(xs: IntArray): Int = xs.size
        fun main() {
            fun block(vararg xs: Int) {
                val a: IntArray = xs
                println(xs.sum())
                println(xs.size)
                println(xs.first())
                println(sinkInts(xs))
                println(xs[0])
                for (x in xs) println(x)
            }
            fun expression(vararg xs: Int) = xs.sum()
            fun strings(vararg xs: String): Int = xs.size
            fun nullableInts(vararg xs: Int?): Int = xs.size
            fun ordinary(xs: IntArray): Int = xs.sum()
            block(1, 2, 3)
            block(*intArrayOf(4, 5))
            println(expression(6, 7))
            println(strings("a", "b"))
            println(nullableInts(1, null))
            println(ordinary(intArrayOf(8, 9)))
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Local vararg bodies must resolve: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let expectedNames = ["block": "IntArray", "expression": "IntArray", "strings": "Array", "nullableInts": "Array", "ordinary": "IntArray"]
        var observedNames: [String: String] = [:]
        for decl in kir.arena.declarations {
            guard case let .function(function) = decl,
                  let expected = expectedNames[ctx.interner.resolve(function.name)]
            else { continue }
            let signature = try #require(sema.symbols.functionSignature(for: function.symbol))
            let parameterSymbol = try #require(signature.valueParameterSymbols.first)
            let parameter = try #require(function.params.first { $0.symbol == parameterSymbol })
            let (_, typeSymbol) = try #require(resolveClassTypeSymbol(parameter.type, sema: sema))
            let actualName = ctx.interner.resolve(typeSymbol.name)
            #expect(actualName == expected)
            observedNames[ctx.interner.resolve(function.name)] = actualName
            if signature.valueParameterIsVararg.first == true {
                #expect(signature.parameterTypes.first != parameter.type, "Call signatures must retain the element type")
            }
        }
        #expect(observedNames == expectedNames)
    }

    @Test
    func localReferenceVarargCallKeepsArrayRepresentation() throws {
        let ctx = try kirContext(from: """
        fun probe(): Int {
            fun va(vararg a: String): Array<out String> = a
            val values = va("x", "y")
            return va(*values, "z").size + va().size
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Local vararg call must resolve: \(ctx.diagnostics.diagnostics)")

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(!callees.contains(runtimeCallee(.arrayToList)), "Local reference varargs must reach the callee as arrays: \(callees)")
        let va = try findKIRFunction(named: "va", in: module, interner: ctx.interner)
        let calls = kirCalls(in: body).filter { $0.symbol == va.symbol }
        #expect(calls.count == 3, "Plain, mixed-spread and empty calls must all reach the local vararg")
        let sema = try #require(ctx.sema)
        for call in calls {
            let packed = try #require(call.arguments.last)
            let packedType = try #require(module.arena.exprType(packed))
            let (_, typeSymbol) = try #require(resolveClassTypeSymbol(packedType, sema: sema))
            #expect(ctx.interner.resolve(typeSymbol.name) == "Array")
        }
    }

    @Test
    func testLocalPrimitiveVarargRejectsGenericArraySink() throws {
        let ctx = makeContextFromSource("""
        fun sink(xs: Array<Int>): Int = xs.size
        fun main() {
            fun local(vararg xs: Int) { sink(xs) }
            local(1, 2)
        }
        """, includeStdlib: true)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0473" })
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }
}

extension BuildKIRRegressionTests {
    @Test func testBuildKIRAddsHiddenTypeTokenForInlineReifiedCalls() throws {
        let (ctx, pickSymbol, mainSymbol, typeParameterSymbol, intType) = makeReifiedCallFixture()

        try BuildKIRPhase().run(ctx)

        let kir = try #require(ctx.kir)
        let pickFunction = try #require(findAllKIRFunctions(in: kir).first { function in
            function.symbol == pickSymbol
        })
        let mainFunction = try #require(findAllKIRFunctions(in: kir).first { function in
            function.symbol == mainSymbol
        })

        let expectedTokenSymbol = SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: typeParameterSymbol)
        let expectedKTypeSymbol = SyntheticSymbolScheme.reifiedKTypeSymbol(for: typeParameterSymbol)
        try #require(pickFunction.params.count == 3)
        #expect(pickFunction.params[1].symbol == expectedTokenSymbol)
        #expect(pickFunction.params[2].symbol == expectedKTypeSymbol)

        guard let callInstruction = mainFunction.body.first(where: { instruction in
            guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else {
                return false
            }
            return symbol == pickSymbol
        }),
            case let .call(_, _, arguments, _, _, _, _, _) = callInstruction
        else {
            Issue.record("Expected main to call inline reified function.")
            return
        }
        try #require(arguments.count == 3)
        let tokenArgument = arguments[1]
        guard case let .intLiteral(tokenLiteral)? = kir.arena.expr(tokenArgument) else {
            Issue.record("Expected hidden type token argument to be lowered as int literal.")
            return
        }
        let sema = try #require(ctx.sema)
        #expect(tokenLiteral == RuntimeTypeCheckToken.encode(type: intType, sema: sema, interner: ctx.interner))
    }

    @Test func testDefaultArgGeneratesStubFunctionInKIR() throws {
        let source = """
        fun greetUser(name: String, greeting: String = "Hello"): String = greeting
        fun main() = greetUser("Alice")
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let allFunctions = findAllKIRFunctions(in: module)
        let stubNames = allFunctions.map { ctx.interner.resolve($0.name) }
            .filter { $0.hasSuffix("$default") }
        #expect(stubNames.contains("greetUser$default"), "Expected greetUser$default stub, got: \(stubNames)")
    }

    @Test func testDefaultArgCallSiteRedirectsToStub() throws {
        let source = """
        fun add(a: Int, b: Int = 10): Int = a + b
        fun main() = add(5)
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(callees.contains("add$default"), "Expected call to add$default stub, got: \(callees)")
    }

    @Test func testDefaultArgStubContainsMaskParameterAndOriginalCall() throws {
        let source = """
        fun compute(x: Int, y: Int = 1, z: Int = 2): Int = x + y + z
        fun main() = compute(10)
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let stubSymbol = try defaultStubSymbol(named: "compute", in: ctx)
        let stubFunction = findAllKIRFunctions(in: module).first { function in
            function.symbol == stubSymbol
        }
        #expect(stubFunction != nil, "Expected compute$default stub function")
        if let stub = stubFunction {
            let paramCount = stub.params.count
            #expect(paramCount >= 4, "Stub should have original params + mask param")
            let stubCallees = extractCallees(from: stub.body, interner: ctx.interner)
            #expect(stubCallees.contains("compute"), "Stub should call original function, got: \(stubCallees)")
        }
    }

    @Test func testDefaultArgEvaluationOrderLeftToRight() throws {
        let source = """
        fun ordered(a: Int = 1, b: Int = 2, c: Int = 3): Int = a + b + c
        fun main() = ordered()
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let stubSymbol = try defaultStubSymbol(named: "ordered", in: ctx)
        let stubFunction = findAllKIRFunctions(in: module).first { function in
            function.symbol == stubSymbol
        }
        #expect(stubFunction != nil, "Expected ordered$default stub function")
        if let stub = stubFunction {
            var labelOrder: [Int32] = []
            for instruction in stub.body {
                if case let .label(id) = instruction {
                    labelOrder.append(id)
                }
            }
            for i in 1 ..< labelOrder.count {
                #expect(labelOrder[i] > labelOrder[i - 1], "Labels should be in ascending order for left-to-right evaluation")
            }
        }
    }
}

extension BuildKIRRegressionTests {
    @Test func reifiedTypeTokenFallbackUsesFirstMaterializedCapture() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let name = interner.intern("T")
        let decoy = symbols.define(kind: .function, name: name, fqName: [name],
                                   declSite: nil, visibility: .private, flags: [.reifiedTypeParameter])
        func parameter(_ owner: String, flags: SymbolFlags) -> SymbolID {
            symbols.define(kind: .typeParameter, name: name, fqName: [interner.intern(owner), name],
                           declSite: nil, visibility: .private, flags: flags)
        }
        let plain = parameter("plain", flags: [])
        let first = parameter("first", flags: [.reifiedTypeParameter])
        let second = parameter("second", flags: [.reifiedTypeParameter])
        let sema = SemaModule(symbols: symbols, types: TypeSystem(), bindings: BindingTable(),
                              diagnostics: DiagnosticEngine(), interner: interner)
        let context = KIRLoweringContext()
        let driver = KIRLoweringDriver(ctx: context)
        let token = SyntheticSymbolScheme.reifiedTypeTokenSymbol(for:)
        for symbol in [decoy, plain, second, first] {
            context.setLocalValue(KIRExprID(rawValue: symbol.rawValue), for: token(symbol))
        }
        #expect(driver.exprLowerer.reifiedTypeTokenSymbol(for: name, sema: sema) == token(first))
        context.clearLocalValue(for: token(first))
        #expect(driver.exprLowerer.reifiedTypeTokenSymbol(for: name, sema: sema) == token(second))
        context.clearLocalValue(for: token(second))
        #expect(driver.exprLowerer.reifiedTypeTokenSymbol(for: name, sema: sema) == nil)
        #expect(driver.exprLowerer.reifiedTypeTokenSymbol(for: interner.intern("missing"), sema: sema) == nil)
        // The real active signature still takes priority over captured values.
        let fnName = interner.intern("current")
        let function = symbols.define(kind: .function, name: fnName, fqName: [fnName],
                                      declSite: nil, visibility: .private)
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: sema.types.unitType,
            isSuspend: false, typeParameterSymbols: [second]), for: function)
        context.setCurrentFunctionSymbol(function)
        context.setLocalValue(KIRExprID(rawValue: 1), for: token(first))
        #expect(driver.exprLowerer.reifiedTypeTokenSymbol(for: name, sema: sema) == token(second))
    }
}
#endif
