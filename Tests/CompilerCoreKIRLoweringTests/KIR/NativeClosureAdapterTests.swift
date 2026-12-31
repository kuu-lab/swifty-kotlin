@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct WorkerExecuteAfterClosureAdapterTests {
    @Test(arguments: [false, true], [false, true])
    func forwardedOperationUsesRuntimeFunctionAndEnvironment(
        includeReceiverInSourceArguments: Bool, reversedNamedArguments: Bool
    ) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let functionType = fixture.types.make(.functionType(FunctionType(
            params: [], returnType: fixture.types.unitType,
            isSuspend: false, nullability: .nonNull
        )))
        let range = makeRange()
        let receiverSource = appendTypedExpr(.nameRef(fixture.interner.intern("worker"), range),
            type: fixture.types.anyType, fixture: fixture)
        let delaySource = appendTypedExpr(.intLiteral(1, range),
            type: fixture.types.longType, fixture: fixture)
        let operationSource = appendTypedExpr(.nameRef(fixture.interner.intern("operation"), range),
            type: functionType, fixture: fixture)
        let receiver = fixture.kirArena.appendTemporary(type: fixture.types.anyType)
        let delay = fixture.kirArena.appendTemporary(type: fixture.types.longType)
        let operation = fixture.kirArena.appendTemporary(type: functionType)
        let bridge = defineSemanticSymbol(in: fixture, kind: .function,
            fqName: ["kotlin", "native", "concurrent", "__kkWorkerExecuteAfter"])
        fixture.symbols.setExternalLinkName("kk_worker_execute_after", for: bridge)
        let delayArg = CallArgument(label: reversedNamedArguments ? fixture.interner.intern("afterMicroseconds") : nil,
            expr: delaySource)
        let operationArg = CallArgument(label: reversedNamedArguments ? fixture.interner.intern("operation") : nil,
            expr: operationSource)
        let originalArgs = (includeReceiverInSourceArguments ? [CallArgument(expr: receiverSource)] : [])
            + (reversedNamedArguments ? [operationArg, delayArg] : [delayArg, operationArg])
        let offset = includeReceiverInSourceArguments ? 1 : 0
        let binding = CallBinding(chosenCallee: bridge, substitutedTypeArguments: [],
            parameterMapping: reversedNamedArguments ? [offset: 1, offset + 1: 0] : [offset: 0, offset + 1: 1])
        #expect(fixture.driver.callLowerer.workerExecuteAfterOperationExpr(
            sourceArgExprs: originalArgs.map(\.expr), callBinding: binding
        ) == operationSource)
        var instructions: [KIRInstruction] = []
        let expanded = fixture.driver.callLowerer.appendClosureArgumentsIfNeeded(
            [receiver, delay, operation], originalArgs: originalArgs,
            callBinding: binding, chosenCallee: bridge, sema: fixture.sema, arena: fixture.kirArena,
            interner: fixture.interner, instructions: &instructions
        )
        try #require(expanded.count == 4)
        #expect(expanded.prefix(2).elementsEqual([receiver, delay]))
        let calls = kirCalls(in: instructions)
        try #require(calls.count == 2)
        #expect(calls.map(\.arguments) == [[operation], [operation]])
        #expect(calls.map(\.callee) == [
            fixture.interner.intern("kk_function_value_fn_ptr"),
            fixture.interner.intern("kk_function_value_closure_raw"),
        ])
        #expect(calls[0].result == expanded[2])
        #expect(calls[1].result == expanded[3])
        #expect(calls.allSatisfy { !$0.canThrow && $0.thrownResult == nil })
    }
}

@Suite
struct FutureInvokeClosureAdapterTests {
    @Test(arguments: [false, true])
    func callbackExpandsToFunctionAndEnvironment(knownCallable: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let functionType = fixture.types.make(.functionType(FunctionType(
            params: [fixture.types.anyType], returnType: fixture.types.anyType,
            isSuspend: false, nullability: .nonNull
        )))
        let source = appendTypedExpr(.nameRef(fixture.interner.intern("code"), makeRange()),
            type: functionType, fixture: fixture)
        let valueSource = appendTypedExpr(.intLiteral(42, makeRange()),
            type: fixture.types.anyType, fixture: fixture)
        let callable = fixture.kirArena.appendTemporary(type: functionType)
        let value = fixture.kirArena.appendTemporary(type: fixture.types.anyType)
        let environment = fixture.kirArena.appendTemporary(type: fixture.types.anyType)
        let function = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["test", "callback"])
        if knownCallable {
            fixture.driver.ctx.registerCallableValue(callable, symbol: function,
                callee: fixture.interner.intern("callback"), captureArguments: [environment], hasClosureParam: true)
        }
        let bridge = defineSemanticSymbol(in: fixture, kind: .function,
            fqName: ["kotlin", "native", "concurrent", "__kkFutureInvoke"])
        fixture.symbols.setExternalLinkName("kk_future_invoke", for: bridge)
        var instructions: [KIRInstruction] = []
        let expanded = fixture.driver.callLowerer.appendClosureArgumentsIfNeeded(
            [callable, value], originalArgs: [CallArgument(expr: source), CallArgument(expr: valueSource)],
            chosenCallee: bridge, sema: fixture.sema, arena: fixture.kirArena,
            interner: fixture.interner, instructions: &instructions
        )
        #expect(expanded.count == 3)
        #expect(expanded.last == value)
        if knownCallable {
            #expect(fixture.kirArena.expr(expanded[0]) == .symbolRef(function))
            #expect(expanded[1] == environment)
        } else {
            #expect(expanded[1] == callable)
            guard case let .symbolRef(adapterSymbol)? = fixture.kirArena.expr(expanded[0]) else {
                Issue.record("Expected a forwarded callback adapter")
                return
            }
            let adapter = try #require(fixture.kirArena.function(for: adapterSymbol))
            #expect(adapter.params.count == 2)
            let invoke = try #require(kirCalls(in: adapter.body).first)
            #expect(invoke.arguments.count == 2)
            #expect(invoke.canThrow)
            let thrown = try #require(invoke.thrownResult)
            #expect(adapter.body.contains(.rethrow(value: thrown)))
        }
    }

    @Test
    func ordinaryHomonymDoesNotExpand() {
        let fixture = makeKIRDirectLoweringFixture()
        let source = appendTypedExpr(.intLiteral(0, makeRange()), type: fixture.types.anyType, fixture: fixture)
        let arguments = (0..<2).map { _ in fixture.kirArena.appendTemporary(type: fixture.types.anyType) }
        let function = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["user", "__kkFutureInvoke"])
        var instructions: [KIRInstruction] = []
        let expanded = fixture.driver.callLowerer.appendClosureArgumentsIfNeeded(
            arguments, originalArgs: [CallArgument(expr: source), CallArgument(expr: source)],
            chosenCallee: function, sema: fixture.sema, arena: fixture.kirArena,
            interner: fixture.interner, instructions: &instructions
        )
        #expect(expanded == arguments)
        #expect(instructions.isEmpty)
    }
}
