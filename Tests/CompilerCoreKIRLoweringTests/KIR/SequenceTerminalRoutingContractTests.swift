import Testing
import RuntimeABI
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
        #expect(canThrow)
        let thrown = try #require(thrownResult)
        #expect(instructions.contains { instruction in
            guard case let .rethrow(value) = instruction else { return false }
            return value == thrown
        })
    }
}

@Suite
struct SequenceTerminalArityRoutingTests {
    @Test
    func shuffledAndAnyRetainOnlyTheirExistingValidUnboundRoutes() throws {
        let fixture = makeSemaModule()
        fixture.types.symbolTable = fixture.symbols
        let interner = fixture.interner
        let sequenceSymbol = fixture.symbols.define(
            kind: .interface, name: interner.intern("Sequence"),
            fqName: ["kotlin", "sequences", "Sequence"].map(interner.intern),
            declSite: nil, visibility: .public, flags: []
        )
        let receiverType = fixture.types.make(.classType(ClassType(
            classSymbol: sequenceSymbol, args: [.invariant(fixture.types.intType)], nullability: .nonNull
        )))
        let lowerer = CallLowerer(driver: KIRLoweringDriver(ctx: KIRLoweringContext()))
        let receiver = ExprID(rawValue: 0)
        func route(_ member: String, _ arity: Int) -> InternedString? {
            lowerer.unresolvedSyntheticMemberCallee(
                memberName: interner.intern(member), receiverExpr: receiver,
                receiverType: receiverType, argumentCount: arity,
                sema: fixture.ctx, interner: interner
            )
        }
        let shuffled = try #require(route("shuffled", 0))
        let randomized = try #require(route("shuffled", 1))
        #expect(shuffled != randomized)
        for (link, arity) in [(shuffled, 1), (randomized, 2)] {
            let abi = try #require(RuntimeABISpec.byName[interner.resolve(link)])
            #expect(abi.parameters.count - (abi.parameters.last?.isThrownResult == true ? 1 : 0) == arity)
        }
        let any = try #require(route("any", 0))
        #expect(RuntimeABISpec.byName[interner.resolve(any)] != nil)
        for member in ["shuffled", "any"] {
            for arity in [-1, 2, 3] {
                #expect(route(member, arity) == nil, "\(member)/\(arity)")
            }
        }
    }

    @Test(arguments: ["unzip", "toMutableList"])
    func receiverOnlyTerminalDoesNotFabricateValueArgumentBridge(_ member: String) throws {
        let fixture = makeSemaModule()
        fixture.types.symbolTable = fixture.symbols
        let interner = fixture.interner
        let sequenceSymbol = fixture.symbols.define(
            kind: .interface,
            name: interner.intern("Sequence"),
            fqName: ["kotlin", "sequences", "Sequence"].map(interner.intern),
            declSite: nil,
            visibility: .public,
            flags: []
        )
        let receiverType = fixture.types.make(.classType(ClassType(
            classSymbol: sequenceSymbol,
            args: [.invariant(fixture.types.intType)],
            nullability: .nonNull
        )))
        let lowerer = CallLowerer(driver: KIRLoweringDriver(ctx: KIRLoweringContext()))
        let receiver = ExprID(rawValue: 0)
        func route(_ arity: Int) -> InternedString? {
            lowerer.unresolvedSyntheticMemberCallee(
                memberName: interner.intern(member),
                receiverExpr: receiver,
                receiverType: receiverType,
                argumentCount: arity,
                sema: fixture.ctx,
                interner: interner
            )
        }
        // These are the actual receiver-only ABI contracts. A malformed
        // unbound KIR request must not fabricate a call with extra operands.
        let valid = try #require(route(0))
        let abi = try #require(RuntimeABISpec.byName[interner.resolve(valid)])
        #expect(abi.parameters.count - (abi.parameters.last?.isThrownResult == true ? 1 : 0) == 1)
        #expect(route(1) == nil)
        #expect(route(2) == nil)
    }
}
