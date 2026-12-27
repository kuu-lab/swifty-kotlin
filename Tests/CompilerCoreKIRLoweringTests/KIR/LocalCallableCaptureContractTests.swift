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
    func receiverLambdaCapturesOnlyTheEnclosingParameter() throws {
        let context = try kirContext(from: """
            fun make(base: Int): Int.(Int) -> Int =
                { increment -> base + this + increment }
            """, includeStdlib: false)
        let module = try #require(context.kir)
        let make = try findKIRFunction(named: "make", in: module, interner: context.interner)
        let lambda = try #require(try findKIRLambdaFunctions(in: context).first)
        let captureArguments = try #require(module.arena.lambdaCaptureArgsBySymbol[lambda.symbol])
        let base = try #require(make.params.first)

        #expect(captureArguments.map { module.arena.expr($0) } == [.symbolRef(base.symbol)])
        #expect(lambda.params.count == 3)
    }
}

@Suite
struct LocalFunctionCaptureExpansionTests {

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
