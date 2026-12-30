import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct ArrayToListCompatibilityTests {
    static let shapes = [
        ("IntArray", "array.toList()"),
        ("LongArray", "array.toList()"),
        ("Array<String?>", "array.toList()"),
        ("LongArray?", "array?.toList()"),
    ]

    @Test
    func sourceDeclarationsProvideAllFormerCompatibilityShapes() throws {
        let source = Self.shapes.enumerated().map { index, shape in
            "fun copyArrayAsList\(index)(array: \(shape.0)) = \(shape.1)"
        }.joined(separator: "\n")
        let context = try kirContext(from: source, includeStdlib: true)
        let module = try #require(context.kir)
        let sema = try #require(context.sema)
        let expected = ["kotlin", "collections", "toList"].map(context.interner.intern)
        for index in Self.shapes.indices {
            let body = try findKIRFunctionBody(named: "copyArrayAsList\(index)", in: module, interner: context.interner)
            let declared = body.compactMap { instruction -> SymbolID? in
                guard case let .call(symbol?, _, arguments, _, _, _, _, _) = instruction,
                      arguments.count == 1,
                      sema.symbols.symbol(symbol)?.fqName == expected
                else { return nil }
                return symbol
            }
            try #require(declared.count == 1)
            let symbol = try #require(declared.first)
            #expect(sema.symbols.isSourceBackedSymbol(symbol))
        }
    }

    @Test(arguments: Self.shapes)
    func missingDeclarationsAreDiagnosedBeforeLowering(arrayType: String, expression: String) throws {
        _ = try semaContext(
            from: "fun copyArrayAsList(array: \(arrayType)) = \(expression)",
            expecting: [.error("KSWIFTK-SEMA-0024", containing: "'toList'")],
            includeStdlib: false
        )
    }
}

@Suite
struct ArrayToMutableListCompatibilityTests {
    @Test(arguments: [
        ("IntArray", "array.toMutableList()"),
        ("LongArray", "array.toMutableList()"),
        ("Array<String?>", "array.toMutableList()"),
        ("LongArray?", "array?.toMutableList()"),
    ])
    func ordinaryLoweringRetainsReceiverOnlyFallback(arrayType: String, expression: String) throws {
        let ctx = try kirContext(
            from: "fun copyArrayAsMutableList(array: \(arrayType)) = \(expression)",
            includeStdlib: false
        )
        let body = try findKIRFunctionBody(named: "copyArrayAsMutableList", in: try #require(ctx.kir), interner: ctx.interner)
        let calls = body.filter { instruction in
            guard case let .call(_, name, _, _, _, _, _, _) = instruction else { return false }
            return ctx.interner.resolve(name) == "kk_array_toMutableList"
        }
        try #require(calls.count == 1)
        guard case let .call(symbol, _, arguments, _, canThrow, thrown, _, _) = calls[0] else {
            Issue.record("Expected a receiver-only array toMutableList runtime call")
            return
        }
        #expect(symbol == nil)
        #expect(arguments.count == 1)
        #expect(!canThrow)
        #expect(thrown == nil)
    }
}

@Suite
struct PrimitiveArrayToTypedArrayCompatibilityTests {
    // Bypass Sema deliberately: primitive array toTypedArray requires a source
    // declaration in ordinary source, but KIR also accepts missing bindings.
    @Test(arguments: ["IntArray", "LongArray", "CharArray"])
    func unresolvedKIRRetainsReceiverOnlyRuntimeCall(_ arrayName: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        let array = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["kotlin", arrayName])
        let arrayType = fixture.types.make(
            .classType(ClassType(classSymbol: array, args: [], nullability: .nonNull))
        )
        let receiver = appendTypedExpr(.intLiteral(0, range), type: arrayType, fixture: fixture)
        let loweredReceiver = fixture.kirArena.appendTemporary(type: arrayType)
        let member = interner.intern("toTypedArray")
        let call = appendTypedExpr(
            .memberCall(receiver: receiver, callee: member, typeArgs: [], args: [], range: range),
            type: fixture.types.anyType,
            fixture: fixture
        )
        var instructions: [KIRInstruction] = []
        let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
            call, receiverExpr: receiver, calleeName: member, args: [], ast: fixture.ast,
            sema: fixture.sema, arena: fixture.kirArena, interner: interner,
            propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
            prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
            loweredReceiverOverride: loweredReceiver
        )
        guard case let .call(symbol, name, arguments, returned, canThrow, thrown, _, _) = try #require(instructions.last) else {
            Issue.record("Expected a receiver-only runtime call")
            return
        }
        #expect(symbol == nil)
        #expect(interner.resolve(name) == "__kk_array_copyOf")
        #expect(arguments == [loweredReceiver])
        #expect(returned == result)
        #expect(!canThrow)
        #expect(thrown == nil)
    }
}

@Suite
struct AtomicArrayInitializerEvaluationTests {
    @Test
    func bareNumericParameterSizesEvaluateFactoryOnceBeforeAllocation() throws {
        let ctx = try kirContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicIntArray
            import kotlin.concurrent.atomics.AtomicLongArray
            fun intInitializer(): (Int) -> Int = { it + 1 }
            fun longInitializer(): (Int) -> Long = { 1L }
            fun ints(size: Int) = AtomicIntArray(size, intInitializer())
            fun longs(size: Int) = AtomicLongArray(size, longInitializer())
            fun intZero() = ints(0)
            fun intThree() = ints(3)
            fun longZero() = longs(0)
            fun longThree() = longs(3)
            """, includeStdlib: false)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let module = try #require(ctx.kir)
        for (function, factory, marker, createLink, storeLink, valueType) in [
            ("ints", "intInitializer", StdlibSpecialCallKind.atomicIntArrayFactory,
                "kk_atomic_int_array_create", "__kk_atomic_int_array_store", sema.types.intType),
            ("longs", "longInitializer", .atomicLongArrayFactory,
                "kk_atomic_long_array_create", "__kk_atomic_long_array_store", sema.types.longType),
        ] {
            let call = try #require(ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.first {
                sema.bindings.stdlibSpecialCallKind(for: $0) == marker
            })
            guard case let .call(_, _, arguments, _)? = ast.arena.expr(call) else {
                Issue.record("Expected the ordinary positional atomic array call")
                continue
            }
            try #require(arguments.count == 2)
            let sizeSymbol = try #require(sema.bindings.identifierSymbol(for: arguments[0].expr))
            let sizeInfo = try #require(sema.symbols.symbol(sizeSymbol))
            #expect(sizeInfo.kind == .valueParameter)
            #expect(!sizeInfo.flags.contains(.mutable))
            #expect(sema.bindings.exprTypes[arguments[0].expr] == sema.types.intType)
            let factorySymbol = try #require(sema.symbols.lookupByShortName(ctx.interner.intern(factory)).first)
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            let factoryIndices = body.indices.filter {
                if case let .call(symbol, _, _, _, _, _, _, _) = body[$0] { return symbol == factorySymbol }
                return false
            }
            try #require(factoryIndices.count == 1)
            let evaluation = try #require(factoryIndices.first)
            guard case let .call(_, _, _, factoryResult?, _, _, _, _) = body[evaluation] else {
                Issue.record("Expected the real function-valued factory result")
                continue
            }
            let allocation = try #require(body.firstIndex {
                if case let .call(_, callee, _, _, _, _, _, _) = $0 {
                    return ctx.interner.resolve(callee) == createLink
                }
                return false
            })
            guard case let .call(_, _, allocationArgs, arrayResult?, _, _, _, _) = body[allocation] else {
                Issue.record("Expected the real array allocation")
                continue
            }
            try #require(allocationArgs.count == 1)
            let size = allocationArgs[0]
            #expect(module.arena.exprType(size) == sema.types.intType)
            let condition = try #require(body.firstIndex {
                if case .jumpIfEqual = $0 { return true }
                return false
            })
            let loopCompare = try #require(body.first {
                if case let .call(_, callee, _, _, _, _, _, _) = $0 {
                    return ctx.interner.resolve(callee) == "kk_op_lt"
                }
                return false
            })
            guard case let .call(_, _, compareArgs, _, _, _, _, _) = loopCompare else { continue }
            #expect(compareArgs.last == size)
            let invokes = body.indices.filter {
                if case let .call(_, callee, _, _, _, _, _, _) = body[$0] {
                    return ctx.interner.resolve(callee) == "kk_function_invoke"
                }
                return false
            }
            try #require(invokes.count == 1)
            let invoke = try #require(invokes.first)
            guard case let .call(_, _, invokeArgs, invokeResult?, _, _, _, _) = body[invoke] else { continue }
            #expect(invokeArgs.first == factoryResult)
            #expect(module.arena.exprType(invokeResult) == valueType)
            let store = try #require(body.firstIndex {
                if case let .call(_, callee, _, _, _, _, _, _) = $0 {
                    return ctx.interner.resolve(callee) == storeLink
                }
                return false
            })
            guard case let .call(_, _, storeArgs, _, _, _, _, _) = body[store] else { continue }
            #expect(storeArgs.first == arrayResult)
            #expect(storeArgs.last == invokeResult)
            #expect(evaluation < allocation)
            #expect(allocation < condition)
            #expect(condition < invoke)
            #expect(invoke < store)
        }
    }

    @Test
    func bareNumericParameterSizesKeepLiteralLambdaBodiesInsideLoop() throws {
        let ctx = try kirContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicIntArray
            import kotlin.concurrent.atomics.AtomicLongArray
            fun intBody(index: Int): Int = index + 1
            fun longBody(index: Int): Long = 4294967297L
            fun ints(size: Int) = AtomicIntArray(size) { intBody(it) }
            fun longs(size: Int) = AtomicLongArray(size) { longBody(it) }
            """, includeStdlib: false)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        for (function, callback, createLink, storeLink) in [
            ("ints", "intBody", "kk_atomic_int_array_create", "__kk_atomic_int_array_store"),
            ("longs", "longBody", "kk_atomic_long_array_create", "__kk_atomic_long_array_store"),
        ] {
            let callbackSymbol = try #require(sema.symbols.lookupByShortName(ctx.interner.intern(callback)).first)
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            let allocation = try #require(body.firstIndex {
                if case let .call(_, callee, _, _, _, _, _, _) = $0 { return ctx.interner.resolve(callee) == createLink }
                return false
            })
            let gate = try #require(body.firstIndex {
                if case .jumpIfEqual = $0 { return true }
                return false
            })
            let callbackIndices = body.indices.filter {
                if case let .call(symbol, _, _, _, _, _, _, _) = body[$0] { return symbol == callbackSymbol }
                return false
            }
            try #require(callbackIndices.count == 1)
            let callbackIndex = try #require(callbackIndices.first)
            let store = try #require(body.firstIndex {
                if case let .call(_, callee, _, _, _, _, _, _) = $0 { return ctx.interner.resolve(callee) == storeLink }
                return false
            })
            #expect(allocation < gate)
            #expect(gate < callbackIndex)
            #expect(callbackIndex < store)
            #expect(!body.contains {
                if case let .call(_, callee, _, _, _, _, _, _) = $0 {
                    return ctx.interner.resolve(callee) == "kk_function_invoke"
                }
                return false
            })
        }
    }

    @Test
    func bareNumericFactoriesEvaluateBeforeAllocationAndLoop() throws {
        let ctx = try kirContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicIntArray
            import kotlin.concurrent.atomics.AtomicLongArray
            fun intInitializer(): (Int) -> Int = { it + 1 }
            fun longInitializer(): (Int) -> Long = { 1L }
            fun ints() = AtomicIntArray(0, intInitializer())
            fun longs() = AtomicLongArray(3, longInitializer())
            """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let module = try #require(ctx.kir)
        for (function, factory, marker) in [
            ("ints", "intInitializer", StdlibSpecialCallKind.atomicIntArrayFactory),
            ("longs", "longInitializer", .atomicLongArrayFactory),
        ] {
            let call = try #require(ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.first {
                sema.bindings.stdlibSpecialCallKind(for: $0) == marker
            })
            let arrayType = try #require(sema.bindings.exprTypes[call])
            let factorySymbol = try #require(sema.symbols.lookupByShortName(ctx.interner.intern(factory)).first)
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            let factoryIndices = body.indices.filter {
                if case let .call(symbol, _, _, _, _, _, _, _) = body[$0] { return symbol == factorySymbol }
                return false
            }
            #expect(factoryIndices.count == 1)
            let evaluation = try #require(factoryIndices.first)
            let allocation = try #require(body.firstIndex {
                guard case let .call(_, _, _, result?, _, _, _, _) = $0 else { return false }
                return module.arena.exprType(result) == arrayType
            })
            let condition = try #require(body.firstIndex {
                if case .jumpIfEqual = $0 { return true }
                return false
            })
            #expect(evaluation < allocation)
            #expect(allocation < condition)
        }
    }
}
