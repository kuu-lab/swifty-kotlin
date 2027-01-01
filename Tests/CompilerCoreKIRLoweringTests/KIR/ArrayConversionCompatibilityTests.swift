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
    static let shapes = [
        ("IntArray", "array.toMutableList()"),
        ("LongArray", "array.toMutableList()"),
        ("Array<String?>", "array.toMutableList()"),
        ("LongArray?", "array?.toMutableList()"),
    ]

    // Ordinary source requires a declaration (#19259); the binding-free KIR
    // bridge from #18791 is a separate compatibility contract.
    @Test(arguments: Self.shapes)
    func missingDeclarationsAreDiagnosedBeforeLowering(arrayType: String, expression: String) throws {
        _ = try semaContext(
            from: "fun copyArrayAsMutableList(array: \(arrayType)) = \(expression)",
            expecting: [.error("KSWIFTK-SEMA-0024", containing: "'toMutableList'")],
            includeStdlib: false
        )
    }

    @Test(arguments: [0, 1, 2, 3])
    func unresolvedKIRRetainsReceiverOnlyRuntimeCall(shape: Int) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let types = fixture.types
        let range = makeRange()
        let isSafe = shape == 3
        let arrayName = ["IntArray", "LongArray", "Array", "LongArray"][shape]
        let array = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["kotlin", arrayName])
        let element = shape == 0 ? types.intType : shape == 2 ? types.makeNullable(types.stringType) : types.longType
        let receiverType = types.make(.classType(ClassType(
            classSymbol: array, args: shape == 2 ? [.invariant(element)] : [],
            nullability: isSafe ? .nullable : .nonNull
        )))
        let receiverExpr = appendTypedExpr(.nullLiteral(range), type: receiverType, fixture: fixture)
        let loweredReceiver = fixture.kirArena.appendTemporary(type: receiverType)
        let member = interner.intern("toMutableList")
        let mutableList = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["kotlin", "collections", "MutableList"])
        let resultType = types.make(.classType(ClassType(
            classSymbol: mutableList, args: [.invariant(element)], nullability: isSafe ? .nullable : .nonNull
        )))
        let call = appendTypedExpr(
            isSafe
                ? .safeMemberCall(receiver: receiverExpr, callee: member, typeArgs: [], args: [], range: range)
                : .memberCall(receiver: receiverExpr, callee: member, typeArgs: [], args: [], range: range),
            type: resultType, fixture: fixture
        )
        var instructions: [KIRInstruction] = []
        let result: KIRExprID
        if isSafe {
            var emit = KIRLoweringEmitContext()
            result = fixture.driver.callLowerer.lowerSafeMemberCallExpr(
                call, receiverExpr: receiverExpr, calleeName: member, args: [],
                shared: fixture.makeShared(), emit: &emit, precomputedReceiverID: loweredReceiver
            )
            instructions = emit.instructions
        } else {
            result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
                call, receiverExpr: receiverExpr, calleeName: member, args: [], ast: fixture.ast,
                sema: fixture.sema, arena: fixture.kirArena, interner: interner,
                propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
                prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
                loweredReceiverOverride: loweredReceiver
            )
        }
        let calls = instructions.filter { instruction in
            guard case let .call(_, name, _, _, _, _, _, _) = instruction else { return false }
            return interner.resolve(name) == "kk_array_toMutableList"
        }
        try #require(calls.count == 1)
        guard case let .call(symbol, _, arguments, returned, canThrow, thrown, _, _) = calls[0] else {
            Issue.record("Expected a receiver-only array toMutableList runtime call")
            return
        }
        #expect(symbol == nil)
        #expect(arguments.count == 1)
        #expect(arguments == [loweredReceiver])
        #expect(returned == result)
        #expect(!canThrow)
        #expect(thrown == nil)
        if isSafe {
            guard case let .jumpIfNotNull(value, target) = try #require(instructions.first) else {
                Issue.record("Expected the safe receiver guard")
                return
            }
            #expect(value == loweredReceiver)
            let callIndex = try #require(instructions.firstIndex(of: calls[0]))
            let labelIndex = try #require(instructions.firstIndex(of: .label(target)))
            #expect(labelIndex < callIndex)
            #expect(instructions[..<labelIndex].contains { instruction in
                if case let .copy(from, to) = instruction {
                    return to == result && fixture.kirArena.expr(from) == .null
                }
                return false
            })
        }
    }

    @Test
    func ordinaryLexicalDeclarationsOwnAllFourShapes() throws {
        let ctx = try kirContext(from: """
        package witness
        fun IntArray.toMutableList(): Int = 71
        fun LongArray.toMutableList(): Int = 72
        fun <T> Array<out T>.toMutableList(): Int = 73
        fun directInt(array: IntArray): Int = array.toMutableList()
        fun directLong(array: LongArray): Int = array.toMutableList()
        fun directGeneric(array: Array<String?>): Int = array.toMutableList()
        fun safeLong(array: LongArray?): Int? = array?.toMutableList()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let expected = ["witness", "toMutableList"].map(ctx.interner.intern)
        for function in ["directInt", "directLong", "directGeneric", "safeLong"] {
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            let calls = kirCalls(in: body)
            #expect(!calls.contains { ctx.interner.resolve($0.callee) == "kk_array_toMutableList" })
            let selected = calls.compactMap { call -> SymbolID? in
                guard let symbol = call.symbol,
                      sema.symbols.symbol(symbol)?.fqName == expected else { return nil }
                #expect(call.arguments.count == 1)
                return symbol
            }
            try #require(selected.count == 1)
            #expect(sema.symbols.isSourceBackedSymbol(selected[0]))
        }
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

    @Test(arguments: ["ints", "longs", "capturedInts", "capturedLongs"])
    func bareNumericMutableSizeFreezesBeforeSelectedInitializerFactory(function: String) throws {
        let ctx = try kirContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicIntArray
            import kotlin.concurrent.atomics.AtomicLongArray
            private var intFactories = 0
            private var longFactories = 0
            private var intCallbacks = 0
            private var longCallbacks = 0
            fun intInitializer(): (Int) -> Int {
                intFactories++
                return { i -> intCallbacks++; i + 1 }
            }
            fun longInitializer(): (Int) -> Long {
                longFactories++
                return { i -> longCallbacks++; 4294967297L + i }
            }
            fun ints(initial: Int): AtomicIntArray {
                var size = initial
                val array = AtomicIntArray(size, intInitializer())
                size += 1
                return array
            }
            fun longs(initial: Int): AtomicLongArray {
                var size = initial
                val array = AtomicLongArray(size, longInitializer())
                size += 1
                return array
            }
            fun capturedInts(initial: Int): AtomicIntArray {
                var size = initial
                fun captureInt(): (Int) -> Int {
                    intFactories++
                    size = 9
                    return { i -> intCallbacks++; i + size }
                }
                return AtomicIntArray(size, captureInt())
            }
            fun capturedLongs(initial: Int): AtomicLongArray {
                var size = initial
                fun captureLong(): (Int) -> Long {
                    longFactories++
                    size = 9
                    return { i -> longCallbacks++; 4294967297L + size + i }
                }
                return AtomicLongArray(size, captureLong())
            }
            fun counters(): String = "$intFactories $intCallbacks $longFactories $longCallbacks"
            """, includeStdlib: false)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let module = try #require(ctx.kir)
        let captured = function.hasPrefix("captured")
        let isLong = function.lowercased().contains("long")
        let factory = captured
            ? (isLong ? "captureLong" : "captureInt")
            : (isLong ? "longInitializer" : "intInitializer")
        let marker: StdlibSpecialCallKind = isLong ? .atomicLongArrayFactory : .atomicIntArrayFactory
        let factorySymbol = try #require(sema.symbols.lookupByShortName(ctx.interner.intern(factory)).first)
        let call = try #require(ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.first { id in
            guard sema.bindings.stdlibSpecialCallKind(for: id) == marker,
                  case let .call(_, _, arguments, _)? = ast.arena.expr(id), arguments.count == 2
            else { return false }
            return sema.bindings.callBinding(for: arguments[1].expr)?.chosenCallee == factorySymbol
        })
        guard case let .call(_, _, arguments, _)? = ast.arena.expr(call) else {
            Issue.record("Expected positional mutable-size factory call")
            return
        }
        #expect(arguments.allSatisfy { $0.label == nil && !$0.isSpread })
        let sizeSymbol = try #require(sema.bindings.identifierSymbol(for: arguments[0].expr))
        let sizeInfo = try #require(sema.symbols.symbol(sizeSymbol))
        #expect(sizeInfo.kind == .local && sizeInfo.flags.contains(.mutable))
        #expect(sema.bindings.exprTypes[arguments[0].expr] == sema.types.intType)
        #expect(sema.symbols.isSourceBackedSymbol(factorySymbol))
        let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
        func callIndices(_ name: String) -> [Int] {
            body.indices.filter {
                if case let .call(_, callee, _, _, _, _, _, _) = body[$0] {
                    return ctx.interner.resolve(callee) == name
                }
                return false
            }
        }
        let factoryIndices = body.indices.filter {
            if case let .call(symbol, _, _, _, _, _, _, _) = body[$0] { return symbol == factorySymbol }
            return false
        }
        try #require(factoryIndices.count == 1)
        let evaluation = try #require(factoryIndices.first)
        let allocation = try #require(callIndices(isLong ? "kk_atomic_long_array_create" : "kk_atomic_int_array_create").first)
        let comparison = try #require(callIndices("kk_op_lt").first)
        let gate = try #require(body.firstIndex {
            if case .jumpIfEqual = $0 { return true }
            return false
        })
        let invokes = callIndices("kk_function_invoke")
        try #require(invokes.count == 1)
        let invoke = try #require(invokes.first)
        let store = try #require(callIndices(isLong ? "__kk_atomic_long_array_store" : "__kk_atomic_int_array_store").first)
        #expect(evaluation < allocation)
        #expect(allocation < comparison && comparison < gate && gate < invoke && invoke < store)
        guard case let .call(_, _, factoryArgs, factoryResult?, _, _, _, _) = body[evaluation],
              case let .call(_, _, allocationArgs, arrayResult?, _, _, _, _) = body[allocation],
              case let .call(_, _, comparisonArgs, _, _, _, _, _) = body[comparison],
              case let .call(_, _, invokeArgs, invokeResult?, _, _, _, _) = body[invoke],
              case let .call(_, _, storeArgs, _, _, _, _, _) = body[store]
        else {
            Issue.record("Expected actual factory/allocation/comparison/invoke/store operands")
            return
        }
        let frozen = try #require(allocationArgs.first)
        #expect(module.arena.exprType(frozen) == sema.types.intType)
        #expect(comparisonArgs.last == frozen)
        #expect(invokeArgs.first == factoryResult)
        #expect(storeArgs.first == arrayResult && storeArgs.last == invokeResult)
        #expect(module.arena.exprType(invokeResult) == (isLong ? sema.types.longType : sema.types.intType))
        let freezeIndex = try #require(body[..<evaluation].lastIndex {
            if case let .copy(_, to) = $0 { return to == frozen }
            return false
        })
        guard case let .copy(sourceSize, _) = body[freezeIndex] else {
            Issue.record("Expected frozen mutable size copy")
            return
        }
        #expect(sourceSize != frozen)
        if captured {
            let load = try #require(body[..<freezeIndex].lastIndex {
                if case let .call(_, callee, _, result, _, _, _, _) = $0 {
                    return ctx.interner.resolve(callee) == "kk_array_get_inbounds" && result == sourceSize
                }
                return false
            })
            guard case let .call(_, _, loadArgs, _, _, _, _, _) = body[load] else {
                Issue.record("Expected actual captured size cell load")
                return
            }
            #expect(factoryArgs.count == 1 && factoryArgs.first == loadArgs.first)
        } else {
            #expect(factoryArgs.isEmpty)
            #expect(body[..<freezeIndex].contains {
                if case let .copy(_, to) = $0 { return to == sourceSize }
                return false
            })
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
