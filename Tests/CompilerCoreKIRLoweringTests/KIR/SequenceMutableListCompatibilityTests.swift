import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct SequenceMutableListCompatibilityTests {
    enum Binding: CaseIterable {
        case none, direct, recovered
    }

    enum Receiver: CaseIterable {
        case sequence, markedSequence, markedIterable
    }

    enum Operation: String, CaseIterable {
        case toMutableList, unzip
    }

    @Test(arguments: Receiver.allCases, Binding.allCases)
    func mutableListFallbackKeepsTheReceiverSpecificRuntimeLink(kind: Receiver, binding: Binding) throws {
        try assertMaterializingFallback(kind: kind, binding: binding, operation: .toMutableList)
    }

    @Test(arguments: Receiver.allCases, Binding.allCases)
    func unzipFallbackUsesCheckedSequenceRuntime(kind: Receiver, binding: Binding) throws {
        try assertMaterializingFallback(kind: kind, binding: binding, operation: .unzip)
    }

    private func assertMaterializingFallback(
        kind: Receiver, binding: Binding, operation: Operation
    ) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        let name = interner.intern(operation.rawValue)
        let sequence = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["kotlin", "sequences", "Sequence"])
        let sequenceType = fixture.types.make(.classType(ClassType(
            classSymbol: sequence, args: [.invariant(fixture.types.intType)], nullability: .nonNull
        )))
        let receiverType = kind == .markedIterable ? fixture.types.anyType : sequenceType
        let receiver = appendTypedExpr(.intLiteral(0, range), type: receiverType, fixture: fixture)
        if kind != .sequence {
            fixture.bindings.markCollectionExpr(receiver)
        }
        let loweredReceiver = fixture.kirArena.appendTemporary(type: receiverType)
        let expr = appendTypedExpr(
            .memberCall(receiver: receiver, callee: name, typeArgs: [], args: [], range: range),
            type: fixture.types.anyType, fixture: fixture
        )
        if binding != .none {
            let tentative = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["synthetic", operation.rawValue])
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
        guard let first = instructions.first,
              case let .call(symbol, callee, operands, returned, canThrow, thrownResult, _, _) = first else {
            Issue.record("Expected the receiver-only materialization bridge")
            return
        }
        #expect(symbol == nil)
        let expectedLink = operation == .unzip ? "kk_sequence_unzip"
            : (kind == .markedIterable ? "__kk_collection_toMutableList" : "kk_sequence_toMutableList")
        #expect(interner.resolve(callee) == expectedLink)
        #expect(operands == [loweredReceiver])
        #expect(returned == result)
        if expectedLink == "__kk_collection_toMutableList" {
            #expect(instructions.count == 1)
            #expect(!canThrow)
            #expect(thrownResult == nil)
        } else {
            #expect(canThrow)
            let thrown = try #require(thrownResult)
            #expect(instructions.contains { instruction in
                guard case let .rethrow(value) = instruction else { return false }
                return value == thrown
            })
        }
    }
}
