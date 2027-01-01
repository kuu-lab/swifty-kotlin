@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RunningReduceBindingTests {
    @Test
    func concreteReceiversKeepTheirOwnReducerAndConversionSignatures() throws {
        let fixture = try CollectionCallFixture("""
            fun inspectRunning(values: Iterable<Int>) {
                val reduced = values.runningReduce { acc, value -> acc + value }
                val indexed = values.runningReduceIndexed { index, acc, value -> acc + index + value }
                println(reduced)
                println(indexed)
            }

            fun inspectOverloads(values: List<Int>) {
                println(values.runningReduce { acc, value -> acc + value })
                println(values.asSequence().runningReduce { acc, value -> acc + value }.toList())
            }
            """)
        let sema = fixture.sema
        let int = sema.types.intType
        let iterableName = "kotlin.collections.Iterable"
        let listName = "kotlin.collections.List"
        let sequenceName = "kotlin.sequences.Sequence"
        let iterable = try fixture.nominal(iterableName, [.invariant(int)])
        let list = try fixture.nominal(listName, [.invariant(int)])
        let sequence = try fixture.nominal(sequenceName, [.invariant(int)])
        let conversion = try fixture.memberCall("asSequence")
        let materialization = try fixture.memberCall("toList")
        #expect(conversion.arguments.isEmpty)
        #expect(materialization.arguments.isEmpty)
        #expect(sema.bindings.exprType(for: conversion.receiver) == list)
        #expect(sema.bindings.exprType(for: materialization.receiver) == sequence)
        for (call, name, receiver, output, result) in [
            (conversion.id, "asSequence", iterableName, sequenceName, sequence),
            (materialization.id, "toList", sequenceName, listName, list),
        ] {
            let signature = try fixture.checkCall(
                call, to: "kotlin.sequences." + name, typeArguments: [int], mapping: [:], result: result
            )
            let generic = fixture.typeParameters(of: signature)
            try #require(generic.count == 1)
            let input = try fixture.nominal(receiver, [.invariant(generic[0])])
            let declaredResult = try fixture.nominal(output, [.invariant(generic[0])])
            #expect(signature.receiverType == input)
            #expect(signature.parameterTypes.isEmpty)
            #expect(signature.returnType == declaredResult)
        }

        let reduced = try fixture.initializer("reduced")
        let indexed = try fixture.initializer("indexed")
        let lazyReduction = materialization.receiver
        let calls = memberCallExprIDs(
            named: "runningReduce", in: fixture.ast, path: fixture.ctx.inputPath(), ctx: fixture.ctx, interner: fixture.ctx.interner
        )
        try #require(calls.count == 3)
        #expect(calls.contains(reduced))
        #expect(calls.contains(lazyReduction))
        let listReduction = try #require(calls.first { $0 != reduced && $0 != lazyReduction })
        var declarations: Set<SymbolID> = []
        for (call, owner, receiverType) in [
            (reduced, iterableName, iterable),
            (indexed, iterableName, iterable),
            (listReduction, listName, list),
            (lazyReduction, sequenceName, sequence),
        ] {
            guard case let .memberCall(receiver, method, _, arguments, _) = fixture.ast.arena.expr(call) else {
                Issue.record("Missing reducer on \(owner)")
                continue
            }
            let name = call == indexed ? "runningReduceIndexed" : "runningReduce"
            let lazy = call == lazyReduction
            let namespace = lazy ? "kotlin.sequences." : "kotlin.collections."
            #expect(fixture.ctx.interner.resolve(method) == name)
            #expect(sema.bindings.exprType(for: receiver) == receiverType)
            if lazy { #expect(receiver == conversion.id) }
            let signature = try fixture.checkCall(
                call, to: namespace + name, typeArguments: [int, int], mapping: [0: 0], result: lazy ? sequence : list
            )
            let binding = try #require(sema.bindings.callBinding(for: call))
            declarations.insert(binding.chosenCallee)
            let parameters = fixture.typeParameters(of: signature)
            try #require(parameters.count == 2)
            let (accumulator, element) = (parameters[0], parameters[1])
            let input = try fixture.nominal(owner, [.invariant(element)])
            let output = try fixture.nominal(lazy ? sequenceName : listName, [.invariant(accumulator)])
            let operands = (call == indexed ? [int] : []) + [accumulator, element]
            let operation = fixture.function(operands, returning: accumulator)
            #expect(signature.receiverType == input)
            #expect(signature.parameterTypes == [operation])
            #expect(signature.typeParameterUpperBounds.last == accumulator)
            #expect(signature.returnType == output)
            let argument = try #require(arguments.first).expr
            let callback = fixture.function(Array(repeating: int, count: operands.count), returning: int)
            #expect(sema.bindings.exprType(for: argument) == callback)
            guard case let .lambdaLiteral(parameters, body, label, _) = fixture.ast.arena.expr(argument) else {
                Issue.record("Missing reducer lambda on \(owner)")
                continue
            }
            let names = call == indexed ? ["index", "acc", "value"] : ["acc", "value"]
            #expect(parameters.map(fixture.ctx.interner.resolve) == names)
            #expect(label.map(fixture.ctx.interner.resolve) == name)
            #expect(sema.bindings.exprType(for: body) == int)
        }
        #expect(declarations.count == 4)
    }
}
