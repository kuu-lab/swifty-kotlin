@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import RuntimeABI

@Suite
struct SequenceCallbackFallbackTests {
    @Test(arguments: ["indexOfFirst", "indexOfLast"])
    func unresolvedMemberPreservesCapturingCallbackAndThrowingABI(_ member: String) throws {
        let lambda = "value >= cutoff"
        let context = makeContextFromSource("""
        fun probe(values: Sequence<Int>, cutoff: Int) = values.\(member) { value -> \(lambda) }
        """, includeStdlib: false)
        try runToKIR(context)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        let calls = body.filter {
            guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
            return context.interner.resolve(callee) == "kk_sequence_" + member
        }
        #expect(calls.count == 1)
        guard case let .call(symbol, _, arguments, _, canThrow, thrown, _, _) = try #require(calls.first) else {
            Issue.record("Expected one fallback call")
            return
        }
        #expect(symbol == nil)
        #expect(canThrow)
        #expect(thrown == nil)
        try #require(arguments.count == 3)
        guard case .symbolRef? = module.arena.expr(arguments[1]) else {
            Issue.record("Expected the callback function address between receiver and capture")
            return
        }
        #expect(module.arena.expr(arguments[2]) != .intLiteral(0))
    }

    @Test(arguments: ["firstNotNullOf", "firstNotNullOfOrNull"])
    func firstNotNullRequiresOrdinaryDeclaration(_ member: String) throws {
        _ = try semaContext(
            from: """
            fun probe(values: Sequence<Int>, cutoff: Int) =
                values.\(member) { value -> if (value >= cutoff) value else null }
            """,
            expecting: [.error("KSWIFTK-SEMA-0024", containing: member)],
            includeStdlib: false
        )
        let context = makeContextFromSource("""
        fun Sequence<Int>.\(member)(transform: (Int) -> Int?): Int = transform(7) ?: 19
        fun probe(values: Sequence<Int>, cutoff: Int) =
            values.\(member)(transform = { value -> if (value >= cutoff) value else null })
        """, includeStdlib: false)
        try runToKIR(context)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let source = try findKIRFunction(named: member, in: module, interner: context.interner)
        let probe = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        #expect(probe.contains {
            guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
            return symbol == source.symbol
        })
    }

    @Test
    func authoritativeKotlinExtensionIsNotReplacedByRuntimeSelector() throws {
        let context = makeContextFromSource("""
        fun Sequence<Int>.indexOfFirst(predicate: (Int) -> Boolean): Int = if (predicate(7)) 72 else 19
        fun probe(values: Sequence<Int>, cutoff: Int) = values.indexOfFirst { value -> value >= cutoff }
        """, includeStdlib: false)
        try runToKIR(context)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let source = try findKIRFunction(named: "indexOfFirst", in: module, interner: context.interner)
        let probe = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        #expect(probe.contains {
            guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
            return symbol == source.symbol
        })
        #expect(!extractCallees(from: probe, interner: context.interner).contains("kk_sequence_indexOfFirst"))
    }
    @Test(arguments: ["onEach", "onEachIndexed"])
    func sideEffectTransformsRequireAndPreserveOrdinaryDeclarations(_ member: String) throws {
        let (callbackType, invokeAction, lambda) = switch member {
        case "onEach":
            ("(Int) -> Unit", "action(7)", "value -> observe(value + cutoff)")
        default:
            ("(Int, Int) -> Unit", "action(0, 7)", "index, value -> observe(index + value + cutoff)")
        }
        _ = try semaContext(
            from: """
            fun observe(value: Int): Unit {}
            fun probe(xs: Sequence<Int>, cutoff: Int) = xs.\(member) { \(lambda) }
            """,
            expecting: [.error("KSWIFTK-SEMA-0024", containing: member)],
            includeStdlib: false
        )
        let context = makeContextFromSource("""
        fun observe(value: Int): Unit {}
        fun Sequence<Int>.\(member)(action: \(callbackType)): Int { \(invokeAction); return 72 }
        fun probe(xs: Sequence<Int>, cutoff: Int): Int = xs.\(member)(action = { \(lambda) })
        """, includeStdlib: false)
        try runToKIR(context)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let source = try findKIRFunction(named: member, in: module, interner: context.interner)
        let probe = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        #expect(probe.contains {
            guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
            return symbol == source.symbol
        })
    }

}

@Suite
struct SequenceTransformFallbackTests {
    @Test(arguments: [
        "filter", "flatMap", "flatMapIndexed", "sortedBy", "sortedByDescending",
    ])
    func capturingCallKeepsFunctionEnvironmentAndEffect(_ member: String) throws {
        let lambda = switch member {
        case "filter": "value -> value >= cutoff"
        case "flatMap": "value -> if (value >= cutoff) values else values"
        case "flatMapIndexed": "index, value -> if (index + value >= cutoff) values else values"
        default: "value -> value + cutoff"
        }
        let canThrowExpected = !["filter", "flatMap", "flatMapIndexed"].contains(member)
        let context = makeContextFromSource("""
        fun probe(values: Sequence<Int>, cutoff: Int) = values.\(member) { \(lambda) }
        """, includeStdlib: false)
        try runToKIR(context)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        let calls = body.filter {
            guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
            return context.interner.resolve(callee) == "kk_sequence_" + member
        }
        #expect(calls.count == 1)
        guard case let .call(symbol, _, arguments, _, canThrow, thrown, _, _) = try #require(calls.first) else {
            Issue.record("Expected one transformation fallback")
            return
        }
        #expect(symbol == nil)
        #expect(canThrow == canThrowExpected)
        #expect(thrown == nil)
        try #require(arguments.count == 3)
        guard case .symbolRef? = module.arena.expr(arguments[1]) else {
            Issue.record("Expected the callback address followed by its environment")
            return
        }
        #expect(module.arena.expr(arguments[2]) != .intLiteral(0))
    }

    @Test
    func selectedKotlinTransformDoesNotUseTheRuntimeFallback() throws {
        let context = makeContextFromSource("""
        fun Sequence<Int>.filter(userPredicate: (Int) -> Boolean): Int = if (userPredicate(8)) 1 else 0
        fun probe(values: Sequence<Int>, cutoff: Int) = values.filter(userPredicate = { value -> value >= cutoff })
        """, includeStdlib: false)
        try runToKIR(context)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let function = try findKIRFunction(named: "filter", in: module, interner: context.interner)
        let probe = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        #expect(probe.contains {
            guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
            return symbol == function.symbol
        })
        #expect(!extractCallees(from: probe, interner: context.interner).contains("kk_sequence_filter"))
    }

    @Test(arguments: ["map", "mapNotNull", "mapIndexed", "mapIndexedNotNull", "filterIndexed"])
    func migratedTransformsRequireAndPreserveOrdinaryDeclarations(_ member: String) throws {
        let (callbackType, body, lambda) = switch member {
        case "map":
            ("(Int) -> Int", "userTransform(7)", "value -> value + cutoff")
        case "mapNotNull":
            ("(Int) -> Int?", "userTransform(7) ?: 9", "value -> if (value >= cutoff) value else null")
        case "mapIndexed":
            ("(Int, Int) -> Int", "userTransform(0, 7)", "index, value -> index + value + cutoff")
        case "mapIndexedNotNull":
            ("(Int, Int) -> Int?", "userTransform(0, 7) ?: 9", "index, value -> if (value >= cutoff) value + index else null")
        default:
            ("(Int, Int) -> Boolean", "if (userTransform(0, 7)) 1 else 0", "index, value -> index + value >= cutoff")
        }
        _ = try semaContext(
            from: """
            fun probe(values: Sequence<Int>, cutoff: Int) = values.\(member) { \(lambda) }
            """,
            expecting: [.error("KSWIFTK-SEMA-0024", containing: member)],
            includeStdlib: false
        )
        let context = makeContextFromSource("""
        fun Sequence<Int>.\(member)(userTransform: \(callbackType)): Int = \(body)
        fun probe(values: Sequence<Int>, cutoff: Int): Int =
            values.\(member)(userTransform = { \(lambda) })
        """, includeStdlib: false)
        try runToKIR(context)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let source = try findKIRFunction(named: member, in: module, interner: context.interner)
        let probe = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        #expect(probe.contains {
            guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
            return symbol == source.symbol
        })
    }

    @Test(arguments: [false, true], ["closure", "raw", "symbol", "opaque"])
    func directCallbackExpansionPreservesMarkedAndKnownShapes(marked: Bool, shape: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let lowerer = fixture.driver.callLowerer
        let functionType = fixture.types.make(.functionType(FunctionType(
            params: [], returnType: fixture.types.unitType, isSuspend: false, nullability: .nonNull
        )))
        let source = appendTypedExpr(.nameRef(interner.intern("callback"), makeRange()), type: functionType, fixture: fixture)
        if marked { fixture.bindings.markCollectionHOFLambdaExpr(source) }
        let target = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["probe", "callback"])
        let lowered = shape == "symbol"
            ? fixture.kirArena.appendExpr(.symbolRef(target), type: functionType)
            : fixture.kirArena.appendTemporary(type: functionType)
        let environment = fixture.kirArena.appendTemporary(type: fixture.types.intType)
        if shape == "closure" || shape == "raw" {
            fixture.driver.ctx.registerCallableValue(
                lowered, symbol: target, callee: interner.intern("callback"),
                captureArguments: [environment], hasClosureParam: shape == "closure"
            )
        }
        var instructions: [KIRInstruction] = []
        #expect(lowerer.addCollectionHOFClosureArguments(
            loweredArgIDs: [lowered], argExprIDs: [], sema: fixture.sema,
            arena: fixture.kirArena, interner: interner, instructions: &instructions
        ) == [lowered])
        #expect(instructions.isEmpty)
        let expanded = lowerer.addCollectionHOFClosureArguments(
            loweredArgIDs: [lowered], argExprIDs: [source], sema: fixture.sema,
            arena: fixture.kirArena, interner: interner, instructions: &instructions
        )
        let shouldExpand = shape == "raw" || (marked && (shape == "closure" || shape == "symbol"))
        guard shouldExpand else {
            #expect(expanded == [lowered])
            #expect(instructions.isEmpty)
            return
        }
        try #require(expanded.count == 2)
        guard case let .symbolRef(pointer)? = fixture.kirArena.expr(expanded[0]) else {
            Issue.record("Expected a registered callback pointer")
            return
        }
        let info = try #require(fixture.driver.ctx.callableValueInfo(for: expanded[0]))
        #expect(info.symbol == pointer)
        #expect(info.hasClosureParam)
        if shape == "raw" {
            #expect(pointer != target)
            let adapter = try #require(fixture.kirArena.function(for: pointer))
            #expect(kirCalls(in: adapter.body).contains { $0.symbol == target })
            #expect(expanded[1] == environment)
        } else if shape == "symbol" {
            #expect(pointer == target)
            #expect(interner.resolve(info.callee).isEmpty)
            #expect(fixture.kirArena.expr(expanded[1]) == .intLiteral(0))
        } else {
            #expect(pointer == target)
            #expect(expanded[1] == environment)
        }
    }
}

@Suite
struct SequenceNoneCallbackABIContractTests {
    @Test
    func bareSequenceNonePredicateRequiresDeclaration() throws {
        let ctx = try semaContext(from: """
        fun direct(values: Sequence<Int>): Boolean = values.none { it > 9 }
        fun captured(values: Sequence<Int>, cutoff: Int): Boolean = values.none { it > cutoff }
        fun opaque(values: Sequence<Int>, predicate: (Int) -> Boolean): Boolean = values.none(predicate)
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "Unresolved member function 'none'", count: 3)],
            includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let none = ctx.interner.intern("none")
        let calls = ast.arena.exprs.indices.compactMap { index -> (ExprID, SourceRange)? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, callee, _, _, range)? = ast.arena.expr(id),
                  callee == none else { return nil }
            return (id, range)
        }
        try #require(calls.count == 3)
        #expect(ctx.errorDiagnostics.count == calls.count)
        for (id, range) in calls {
            let errors = ctx.errorDiagnostics.filter { $0.primaryRange == range }
            try #require(errors.count == 1)
            #expect(errors[0].code == "KSWIFTK-SEMA-0024")
            #expect(sema.bindings.callBinding(for: id) == nil)
        }
    }

    // The ABI mechanism remains useful to verify independently of source
    // applicability. A declarationless predicate call cannot reach valid KIR.
    @Test(arguments: ["direct", "captured", "opaque"])
    func legacyNoneCallbackRetainsABIEnvironment(route: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let owner = defineSemanticSymbol(in: fixture, kind: .interface,
                                         fqName: ["kotlin", "sequences", "Sequence"])
        let receiverType = fixture.types.make(.classType(ClassType(
            classSymbol: owner, args: [.invariant(fixture.types.intType)], nullability: .nonNull
        )))
        let callbackType = fixture.types.make(.functionType(FunctionType(
            params: [fixture.types.intType], returnType: fixture.types.booleanType
        )))
        let receiverExpr = appendTypedExpr(.nameRef(interner.intern("values"), makeRange()),
                                           type: receiverType, fixture: fixture)
        let callbackExpr = appendTypedExpr(.nameRef(interner.intern("predicate"), makeRange()),
                                           type: callbackType, fixture: fixture)
        let receiver = fixture.kirArena.appendTemporary(type: receiverType)
        let callback = fixture.kirArena.appendTemporary(type: callbackType)
        let capture = fixture.kirArena.appendTemporary(type: fixture.types.intType)
        let target = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["probe", "predicate"])
        if route != "opaque" {
            fixture.driver.ctx.registerCallableValue(
                callback, symbol: target, callee: interner.intern("predicate"),
                captureArguments: route == "captured" ? [capture] : [], hasClosureParam: false
            )
        }
        let result = fixture.kirArena.appendTemporary(type: fixture.types.booleanType)
        let args = [CallArgument(expr: callbackExpr)]
        var body: [KIRInstruction] = []
        let lowered = fixture.driver.callLowerer.lowerLegacySequenceIterableSingleArgFallback(
            receiverExpr: receiverExpr, calleeName: interner.intern("none"), args: args,
            sema: fixture.sema, arena: fixture.kirArena, interner: interner,
            isSourceBackedTerminalCall: false, loweredReceiverID: receiver,
            normalizedArgIDs: [callback], result: result, instructions: &body
        )
        #expect(lowered == result)
        let abi = try #require(RuntimeABISpec.byName["kk_sequence_none"])
        #expect(abi.isThrowing)
        #expect(abi.parameters.last?.isThrownResult == true)
        let calls = kirCalls(in: body).filter { interner.resolve($0.callee) == abi.name }
        try #require(calls.count == 1)
        let call = calls[0]
        #expect(call.canThrow)
        #expect(call.result == result)
        try #require(call.arguments.count == abi.parameters.count - 1)
        #expect(call.arguments[0] == receiver)
        if route == "captured" {
            #expect(call.arguments[2] == capture)
            #expect(!body.contains {
                guard case let .constValue(id, .intLiteral(value)) = $0 else { return false }
                return id == call.arguments[2] && value == 0
            })
        } else if route == "direct" {
            #expect(fixture.kirArena.expr(call.arguments[2]) == .intLiteral(0))
        }
        if route == "opaque" {
            let extraction = kirCalls(in: body)
            #expect(extraction.contains {
                interner.resolve($0.callee) == "kk_function_value_fn_ptr" && $0.result == call.arguments[1]
            })
            #expect(extraction.contains {
                interner.resolve($0.callee) == "kk_function_value_closure_raw" && $0.result == call.arguments[2]
            })
        } else {
            #expect(fixture.kirArena.expr(call.arguments[1]) == .symbolRef(target))
        }
        // Source-backed declarations are not eligible for this direct mechanism.
        var ordinary: [KIRInstruction] = []
        #expect(fixture.driver.callLowerer.lowerLegacySequenceIterableSingleArgFallback(
            receiverExpr: receiverExpr, calleeName: interner.intern("none"), args: args,
            sema: fixture.sema, arena: fixture.kirArena, interner: interner,
            isSourceBackedTerminalCall: true, loweredReceiverID: receiver,
            normalizedArgIDs: [callback], result: result, instructions: &ordinary
        ) == nil)
        #expect(ordinary.isEmpty)
    }

    @Test
    func sourceSelectedNoneKeepsOrdinaryDeclaration() throws {
        let ctx = try kirContext(from: """
        fun Sequence<Int>.none(predicate: (Int) -> Boolean): Boolean = predicate(7)
        fun ordinary(values: Sequence<Int>, predicate: (Int) -> Boolean): Boolean = values.none(predicate)
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let selected = try findKIRFunction(named: "none", in: module, interner: ctx.interner)
        let body = try findKIRFunctionBody(named: "ordinary", in: module, interner: ctx.interner)
        #expect(body.contains {
            guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
            return symbol == selected.symbol
        })
    }

    @Test(arguments: [0, 1], ["opaque", "primitive", "reference"])
    func generateSequenceCallbackKeepsOriginalAndAdaptedPointerShapes(arity: Int, route: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let returnType = route == "primitive" ? fixture.types.intType : fixture.types.anyType
        let functionType = fixture.types.make(.functionType(FunctionType(
            params: Array(repeating: fixture.types.anyType, count: arity),
            returnType: returnType, isSuspend: false, nullability: .nonNull
        )))
        let source = appendTypedExpr(.nameRef(interner.intern("next"), makeRange()), type: functionType, fixture: fixture)
        let callable = fixture.kirArena.appendTemporary(type: functionType)
        let environment = fixture.kirArena.appendTemporary(type: fixture.types.intType)
        let target = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["probe", "next"])
        if route != "opaque" {
            fixture.driver.ctx.registerCallableValue(
                callable, symbol: target, callee: interner.intern("next"),
                captureArguments: arity == 0 ? [] : [environment], hasClosureParam: true
            )
        }
        var instructions: [KIRInstruction] = []
        let expanded = fixture.driver.callLowerer.expandGenerateSequenceNextFunction(
            loweredArgID: callable, argExprID: source, valueParameterCount: arity,
            sema: fixture.sema, arena: fixture.kirArena, interner: interner,
            instructions: &instructions
        )
        guard case let .symbolRef(pointer)? = fixture.kirArena.expr(expanded.fnPtr) else {
            Issue.record("Expected a callable pointer")
            return
        }
        if route == "opaque" {
            #expect(expanded.closureRaw == callable)
            #expect(instructions == [.constValue(result: expanded.fnPtr, value: .symbolRef(pointer))])
            let adapter = try #require(fixture.kirArena.function(for: pointer))
            #expect(adapter.params.count == arity + 1)
            let invoke = try #require(kirCalls(in: adapter.body).first)
            #expect(invoke.callee == KIRRuntimeFunction.functionInvoke(arity: arity).name(in: interner))
            #expect(invoke.arguments.count == arity + 1)
            #expect(invoke.canThrow)
            #expect(invoke.thrownResult != nil)
            return
        }
        if arity == 0 {
            #expect(fixture.kirArena.expr(expanded.closureRaw) == .intLiteral(0))
        } else {
            #expect(expanded.closureRaw == environment)
        }
        guard case let .constValue(_, value) = try #require(instructions.first) else {
            Issue.record("Expected the original callable reference before any adapter")
            return
        }
        #expect(value == .symbolRef(target))
        if route == "reference" {
            #expect(pointer == target)
        } else {
            #expect(pointer != target)
            let adapter = try #require(fixture.kirArena.function(for: pointer))
            #expect(adapter.params.count == arity + 1)
            let calls = kirCalls(in: adapter.body)
            let original = try #require(calls.first)
            #expect(original.symbol == target)
            #expect(original.arguments.count == arity + 1)
            let boxed = try #require(calls.last)
            let expectedBox = try #require(BoxingCalleeTable(interner: interner).boxCallee(
                for: .primitive(.int, .nonNull), requireNonNull: false
            ))
            #expect(boxed.callee == expectedBox)
            let originalResult = try #require(original.result)
            let boxedResult = try #require(boxed.result)
            #expect(boxed.arguments == [originalResult])
            #expect(adapter.body.contains(.returnValue(boxedResult)))
        }
    }
}
