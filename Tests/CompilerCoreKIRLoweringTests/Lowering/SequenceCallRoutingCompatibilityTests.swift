import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct SequenceSortedSetCompatibilityTests {
    enum Binding: CaseIterable {
        case none, direct, recovered
    }

    @Test(arguments: [false, true], Binding.allCases)
    func sortedSetFallbackIsReceiverOnlyAndNonthrowing(markedIterable: Bool, binding: Binding) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        let name = interner.intern("toSortedSet")
        let sequence = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["kotlin", "sequences", "Sequence"])
        let sequenceType = fixture.types.make(.classType(ClassType(
            classSymbol: sequence, args: [.invariant(fixture.types.intType)], nullability: .nonNull
        )))
        let receiverType = markedIterable ? fixture.types.anyType : sequenceType
        let receiver = appendTypedExpr(.intLiteral(0, range), type: receiverType, fixture: fixture)
        if markedIterable {
            fixture.bindings.markCollectionExpr(receiver)
        }
        let loweredReceiver = fixture.kirArena.appendTemporary(type: receiverType)
        let expr = appendTypedExpr(
            .memberCall(receiver: receiver, callee: name, typeArgs: [], args: [], range: range),
            type: fixture.types.anyType, fixture: fixture
        )
        if binding != .none {
            let tentative = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["synthetic", "toSortedSet"])
            fixture.symbols.setFunctionSignature(FunctionSignature(
                receiverType: receiverType, parameterTypes: [], returnType: fixture.types.anyType
            ), for: tentative)
            if binding == .recovered {
                fixture.bindings.bindCallableTarget(expr, target: .symbol(tentative))
            } else {
                fixture.bindings.bindCall(
                    expr, binding: CallBinding(chosenCallee: tentative, substitutedTypeArguments: [], parameterMapping: [:])
                )
            }
        }
        var instructions: [KIRInstruction] = []
        let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
            expr, receiverExpr: receiver, calleeName: name, args: [], ast: fixture.ast,
            sema: fixture.sema, arena: fixture.kirArena, interner: interner,
            propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
            prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
            loweredReceiverOverride: loweredReceiver
        )
        try #require(instructions.count == 1)
        guard case let .call(symbol, callee, operands, returned, canThrow, thrownResult, _, _) = instructions[0] else {
            Issue.record("Expected the receiver-only nonthrowing sorted-set bridge")
            return
        }
        #expect(symbol == nil)
        #expect(interner.resolve(callee) == "kk_sequence_toSortedSet")
        #expect(operands == [loweredReceiver])
        #expect(returned == result)
        #expect(!canThrow)
        #expect(thrownResult == nil)
    }
}

#if canImport(Testing)
import Foundation
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport
import TestStdlibCache

@Suite
struct SequenceFlatMapLoweringRoutingTests {
    @Test
    func scalarFlatMapPlanPreservesEveryCallbackAndReceiverCombination() throws {
        typealias Planner = LeanSequenceFlatMapPlanner
        let operations: [Planner.Operation] = [.flatMap, .flatMapIndexed]
        let callbacks: [Planner.CallbackForm] = [.packedFunctionValue, .expandedCalleeEnvironment]
        for operation in operations {
            for callback in callbacks {
                for flags in 0 ..< 8 {
                    let sequence = flags & 1 != 0
                    let array = flags & 2 != 0
                    let stdlib = flags & 4 != 0
                    let plan = try #require(Planner.plan(
                        operation: operation, callbackForm: callback,
                        receiverIsSequence: sequence, receiverIsArray: array, isSequenceStdlibFunction: stdlib
                    ))
                    let rewrite = sequence && !array && stdlib
                    let action: Planner.Action = !rewrite ? .preserve
                        : (callback == .packedFunctionValue ? .unpackPackedFunctionValue : .useExpandedCalleeEnvironment)
                    #expect(plan.action == action)
                    #expect(plan.resultIsSequence == rewrite)
                }
            }
        }
    }

    private func lowerSource(_ source: String, moduleName: String) throws -> (CompilationContext, KIRModule) {
        TestStdlibCache.shared.prepare()
        let stdlibLibraryPath = try #require(CompilerOptions.defaultStdlibLibraryPath)
        var result: (CompilationContext, KIRModule)?
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: moduleName,
                emit: .kirDump,
                includeStdlib: true,
                stdlibLibraryPath: stdlibLibraryPath,
                allowDefaultStdlibLibrary: true
            )
            try runToKIR(ctx)
            #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
            result = (ctx, try runCollectionLiteralPassOnly(ctx))
        }
        return try #require(result)
    }

    private func call(
        named name: String,
        in body: [KIRInstruction],
        interner: StringInterner
    ) throws -> LoweringTestCall {
        let matches = loweringCalls(in: body).filter { interner.resolve($0.callee) == name }
        try #require(matches.count == 1, "Expected one \(name) call, got: \(matches)")
        return try #require(matches.first)
    }

    @Test
    func sourceBackedFlatMapShadowKeepsItsCall() throws {
        let (ctx, module) = try lowerSource(
            """
            fun flatMap(sequence: Sequence<Int>, transform: (Int) -> Iterable<Int>): Sequence<Int> = sequence

            fun main() {
                val result = flatMap(sequenceOf(1), { listOf(it) })
                println(result)
            }
            """,
            moduleName: "SequenceFlatMapSourceShadow"
        )
        let sema = try #require(ctx.sema)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let shadow = try call(named: "flatMap", in: body, interner: ctx.interner)
        let symbol = try #require(shadow.symbol)
        #expect(sema.symbols.isSourceBackedSymbol(symbol))
        #expect(!loweringCalls(in: body).contains { ctx.interner.resolve($0.callee) == "kk_sequence_flatMap" })
    }

}
#endif
