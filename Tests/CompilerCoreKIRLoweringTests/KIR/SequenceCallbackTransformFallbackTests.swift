@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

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
        if ["filter", "flatMap", "flatMapIndexed"].contains(member) {
            // Their ordinary declarations now own admission. Keep the exact
            // bare probe, but do not treat error-recovery KIR as a valid callback ABI.
            let probe = "fun probe(values: Sequence<Int>, cutoff: Int) = values.\(member) { \(lambda) }"
            let missing = try semaContext(
                from: probe,
                expecting: [.error("KSWIFTK-SEMA-0024", containing: member)],
                includeStdlib: false
            )
            let errors = missing.diagnostics.diagnostics.filter { $0.severity == .error }
            try #require(errors.count == 1)
            #expect(errors[0].code == "KSWIFTK-SEMA-0024")
            let missingAST = try #require(missing.ast)
            let missingSema = try #require(missing.sema)
            let missingCalls = missingAST.arena.exprs.indices.compactMap { offset -> ExprID? in
                let id = ExprID(rawValue: Int32(offset))
                guard case let .memberCall(_, name, _, _, range)? = missingAST.arena.expr(id),
                      missing.interner.resolve(name) == member else { return nil }
                #expect(errors[0].primaryRange == range)
                return id
            }
            try #require(missingCalls.count == 1)
            #expect(missingSema.bindings.callBinding(for: missingCalls[0]) == nil)

            // Actual source declaration / invocation: keep the same capturing
            // lambda, typed callback, and ordinary source call rather than
            // synthesizing the retired unbound three-word call.
            let (callbackType, callbackBody, arity) = switch member {
            case "filter":
                ("(Int) -> Boolean", "{ if (transform(7)) return this; return this }", 1)
            case "flatMap":
                ("(Int) -> Sequence<Int>", "= transform(7)", 1)
            default:
                ("(Int, Int) -> Sequence<Int>", "= transform(0, 7)", 2)
            }
            let context = try kirContext(from: """
            fun Sequence<Int>.\(member)(transform: \(callbackType)): Sequence<Int> \(callbackBody)
            \(probe)
            """, includeStdlib: false)
            let module = try #require(context.kir)
            let sema = try #require(context.sema)
            let ast = try #require(context.ast)
            let source = try findKIRFunction(named: member, in: module, interner: context.interner)
            #expect(sema.symbols.isSourceBackedSymbol(source.symbol))
            let calls = ast.arena.exprs.indices.compactMap { offset -> ExprID? in
                let id = ExprID(rawValue: Int32(offset))
                guard case let .memberCall(_, name, _, _, _)? = ast.arena.expr(id),
                      context.interner.resolve(name) == member else { return nil }
                return id
            }
            try #require(calls.count == 1)
            #expect(sema.bindings.callBinding(for: calls[0])?.chosenCallee == source.symbol)
            let lambdas = ast.arena.exprs.indices.compactMap { offset -> ExprID? in
                let id = ExprID(rawValue: Int32(offset))
                guard case .lambdaLiteral = ast.arena.expr(id) else { return nil }
                return id
            }
            try #require(lambdas.count == 1)
            let captures = sema.bindings.captureSymbolsByExpr[lambdas[0]] ?? []
            let names = Set(captures.compactMap { sema.symbols.symbol($0) }.map { context.interner.resolve($0.name) })
            #expect(names.contains("cutoff"))
            if member != "filter" {
                #expect(names.contains("values"))
            }
            let body = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
            let sourceCalls = kirCalls(to: source.symbol, in: body)
            try #require(sourceCalls.count == 1)
            try #require(sourceCalls[0].arguments.count == 2)
            let invokeCalls = kirCalls(to: .functionInvoke(arity: arity), in: source.body, interner: context.interner)
            try #require(invokeCalls.count == 1)
            #expect(invokeCalls[0].arguments.count == arity + 1)
            let creations = kirCalls(to: .functionCreate(arity: arity), in: body, interner: context.interner)
            let functionValue = sourceCalls[0].arguments[1]
            let created = try #require(creations.first { $0.result == functionValue })
            try #require(created.arguments.count == 2)
            guard case .symbolRef? = module.arena.expr(created.arguments[0]) else {
                Issue.record("Expected an ordinary callable adapter address")
                return
            }
            #expect(module.arena.expr(created.arguments[1]) != .intLiteral(0))
            #expect(!extractCallees(from: body, interner: context.interner).contains("kk_sequence_" + member))
            return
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
