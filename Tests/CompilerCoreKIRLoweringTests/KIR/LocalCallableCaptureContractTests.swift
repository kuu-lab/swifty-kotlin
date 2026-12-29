@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CompletionCallbackCaptureContractTests {
    @Test(arguments: [false, true], [0, 1, 2])
    func expandsHandlerAfterExistingPrefix(job: Bool, callableMode: Int) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let functionType = fixture.types.make(.functionType(FunctionType(
            params: [fixture.types.nullableAnyType], returnType: fixture.types.unitType,
            isSuspend: false, nullability: .nonNull
        )))
        let prefixCount = job ? 3 : 1
        let prefix = (0..<prefixCount).map { _ in fixture.kirArena.appendTemporary(type: fixture.types.anyType) }
        let source = appendTypedExpr(.nameRef(fixture.interner.intern("handler"), makeRange()),
            type: functionType, fixture: fixture)
        let prefixSources = (0..<prefixCount).map { index in
            CallArgument(expr: appendTypedExpr(.intLiteral(Int64(index), makeRange()),
                type: fixture.types.intType, fixture: fixture))
        }
        let originalArgs = prefixSources + [CallArgument(expr: source)]
        let callable = fixture.kirArena.appendTemporary(type: functionType)
        let environment = fixture.kirArena.appendTemporary(type: fixture.types.anyType)
        let function = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["test", "handler"])
        if callableMode != 0 {
            fixture.driver.ctx.registerCallableValue(callable, symbol: function,
                callee: fixture.interner.intern("handler"), captureArguments: [environment], hasClosureParam: callableMode == 1)
        }
        let bridge = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["test", "completionBridge"])
        fixture.symbols.setExternalLinkName(job ? "__kk_job_invoke_on_completion" : "__kk_channel_invoke_on_close", for: bridge)
        let arguments = prefix + [callable]
        var instructions: [KIRInstruction] = []
        let rejected = fixture.driver.callLowerer.appendClosureArgumentsIfNeeded(
            arguments, originalArgs: Array(originalArgs.dropLast()), chosenCallee: bridge,
            sema: fixture.sema, arena: fixture.kirArena, interner: fixture.interner, instructions: &instructions
        )
        #expect(rejected == arguments)
        #expect(instructions.isEmpty)
        let expanded = fixture.driver.callLowerer.appendClosureArgumentsIfNeeded(
            arguments, originalArgs: originalArgs, chosenCallee: bridge,
            sema: fixture.sema, arena: fixture.kirArena, interner: fixture.interner, instructions: &instructions
        )
        try #require(expanded.count == prefixCount + 2)
        #expect(expanded.prefix(prefixCount).elementsEqual(prefix))
        let pair = Array(expanded.suffix(2))
        if callableMode == 1 {
            #expect(pair[1] == environment)
            #expect(fixture.kirArena.expr(pair[0]) == .symbolRef(function))
            #expect(instructions == [.constValue(result: pair[0], value: .symbolRef(function))])
        } else if callableMode == 2 {
            #expect(pair[1] == environment)
            guard case let .symbolRef(adapterSymbol)? = fixture.kirArena.expr(pair[0]) else {
                Issue.record("Expected a registered callback adapter")
                return
            }
            #expect(adapterSymbol != function)
            let adapter = try #require(fixture.kirArena.function(for: adapterSymbol))
            #expect(adapter.params.count == 2)
            #expect(kirCalls(in: adapter.body).contains { $0.symbol == function })
            #expect(instructions.count == 2)
            #expect(instructions.last == .constValue(result: pair[0], value: .symbolRef(adapterSymbol)))
        } else {
            let calls = kirCalls(in: instructions)
            try #require(calls.count == 2)
            #expect(instructions.count == 2)
            #expect(calls.map(\.arguments) == [[callable], [callable]])
            #expect(calls.map(\.callee) == [
                fixture.interner.intern("kk_function_value_fn_ptr"),
                fixture.interner.intern("kk_function_value_closure_raw"),
            ])
            #expect(calls[0].result == pair[0])
            #expect(calls[1].result == pair[1])
            #expect(calls.allSatisfy { !$0.canThrow && $0.thrownResult == nil })
        }
    }
}

struct LambdaCaptureEligibilityTests {

    @Test
    func deferredCaptureSeedPreservesTypedStorageDefaults() {
        let fixture = makeKIRDirectLoweringFixture()
        let cases: [(TypeKind, KIRExprKind)] = [
            (.unit, .unit), (.nullableUnit, .null), (.platformUnit, .null),
            (.primitive(.boolean, .nonNull), .boolLiteral(false)),
            (.primitive(.float, .nullable), .floatLiteral(0)),
            (.primitive(.double, .platformType), .doubleLiteral(0)),
            (.primitive(.int, .nonNull), .intLiteral(0)),
            (.nothing(.nonNull), .intLiteral(0)), (.nothing(.nullable), .null),
            (.stringStruct(.nonNull), .null), (.any(.nullable), .null),
            (.error, .intLiteral(0)),
        ]
        for (kind, expected) in cases {
            let type = fixture.types.make(kind)
            #expect(defaultKIRStorageValueKind(for: type, sema: fixture.sema) == expected)
            var instructions: [KIRInstruction] = []
            let seed = deferredLocalCaptureCellSeedValue(
                for: type, sema: fixture.sema, arena: fixture.kirArena, instructions: &instructions
            )
            #expect(fixture.kirArena.exprType(seed) == type)
            #expect(fixture.kirArena.expr(seed) == expected)
            #expect(instructions == [.constValue(result: seed, value: expected)])
        }
    }

    @Test
    func receiverLambdaCapturesOnlyTheEnclosingParameter() throws {
        let context = try kirContext(from: """
            fun make(base: Int): Int.(Int) -> Int =
                { increment -> base + this + increment }
            fun makePlain(): Int.(Int) -> Int =
                { increment -> this + increment }
            """, includeStdlib: false)
        let module = try #require(context.kir)
        let make = try findKIRFunction(named: "make", in: module, interner: context.interner)
        let lambdas = try findKIRLambdaFunctions(in: context)
        let lambda = try #require(lambdas.first { $0.params.count == 3 })
        let plain = try #require(lambdas.first { $0.params.count == 2 })
        let captureArguments = try #require(module.arena.lambdaCaptureArgsBySymbol[lambda.symbol])
        let base = try #require(make.params.first)

        #expect(captureArguments.map { module.arena.expr($0) } == [.symbolRef(base.symbol)])
        #expect(lambda.params.count == 3)
        #expect((module.arena.lambdaCaptureArgsBySymbol[plain.symbol] ?? []).isEmpty)
        let sema = try #require(context.sema)
        for function in [lambda, plain] {
            let returned = try #require(function.body.compactMap { instruction -> KIRExprID? in
                if case let .returnValue(value) = instruction { return value }
                return nil
            }.last)
            #expect(module.arena.exprType(returned) == sema.types.intType)
            #expect(function.body.last == .endBlock)
        }
    }
}

@Suite
struct LocalFunctionCaptureExpansionTests {

    @Test
    func captureExpansionUsesBindingOrderAndReusesMutableCells() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let function = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["local"], flags: [.localFunction])
        let empty = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["empty"], flags: [.localFunction])
        let first = defineSemanticSymbol(in: fixture, kind: .local, fqName: ["first"], flags: [.mutable])
        let constant = defineSemanticSymbol(in: fixture, kind: .valueParameter, fqName: ["constant"])
        let second = defineSemanticSymbol(in: fixture, kind: .local, fqName: ["second"], flags: [.mutable])
        let original: [SymbolID: KIRExprID] = [
            first: fixture.kirArena.appendExpr(.intLiteral(11), type: fixture.types.intType),
            constant: fixture.kirArena.appendExpr(.intLiteral(22), type: fixture.types.intType),
            second: fixture.kirArena.appendExpr(.intLiteral(33), type: fixture.types.intType),
        ]
        for (symbol, value) in original {
            fixture.driver.ctx.setLocalValue(value, for: symbol)
        }
        fixture.bindings.bindLocalFunctionCaptureSymbols(function, symbols: [second, constant, first, second])
        let symbols = [first, constant, second].sorted { $0.rawValue < $1.rawValue }
        #expect(fixture.bindings.localFunctionCaptureSymbols(for: function) == symbols)

        var instructions: [KIRInstruction] = []
        func expand(_ symbol: SymbolID, missingCaptureKind: String) -> [KIRExprID] {
            fixture.driver.lambdaLowerer.localFunctionCaptureValues(
                for: symbol, missingCaptureKind: missingCaptureKind, sema: fixture.sema,
                arena: fixture.kirArena, interner: fixture.interner, instructions: &instructions
            )
        }
        #expect(expand(empty, missingCaptureKind: "local operator").isEmpty)
        #expect(instructions.isEmpty)
        let values = expand(function, missingCaptureKind: "local function")
        let firstCell = try #require(fixture.driver.ctx.mutableCaptureCell(for: first))
        let secondCell = try #require(fixture.driver.ctx.mutableCaptureCell(for: second))
        let constantValue = try #require(original[constant])
        let expected: [SymbolID: KIRExprID] = [first: firstCell, constant: constantValue, second: secondCell]
        #expect(values == symbols.compactMap { expected[$0] })
        #expect(firstCell != secondCell)
        let orderedMutables = symbols.filter { $0 != constant }
        let stores = kirCalls(in: instructions).filter { $0.arguments.count == 3 }
        #expect(stores.compactMap { $0.arguments.first } == orderedMutables.compactMap { expected[$0] })
        #expect(stores.compactMap { $0.arguments.last } == orderedMutables.compactMap { original[$0] })
        let firstInstructions = instructions
        let expressionCount = fixture.kirArena.expressions.count
        #expect(expand(function, missingCaptureKind: "local component function") == values)
        #expect(instructions == firstInstructions)
        #expect(fixture.kirArena.expressions.count == expressionCount)
    }

    @Test
    func recursiveCallInsideStoredLambdaReceivesLocalFunctionCapture() throws {
        let context = try kirContext(from: """
        fun host(seed: Int): Int {
            fun descend(n: Int): Int {
                if (n == 0) return seed
                val again: (Int) -> Int = { next -> descend(next) }
                return again(n - 1)
            }
            return descend(2)
        }
        """, includeStdlib: false)
        let module = try #require(context.kir)
        let lambda = try #require(module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration,
                  context.interner.resolve(function.name).hasPrefix("kk_lambda_")
            else { return nil }
            return function
        }.first)
        let recursiveCallArguments = try #require(lambda.body.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  context.interner.resolve(callee) == "descend"
            else { return nil }
            return arguments
        }.first)
        #expect(recursiveCallArguments.count == 2)
        #expect(module.arena.lambdaCaptureArgsBySymbol[lambda.symbol]?.count == 2)
    }
}
