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

@Suite
struct SequenceRightReductionRoutingTests {
    @Test(arguments: ["reduceRight", "reduceRightIndexed", "reduceRightOrNull", "reduceRightIndexedOrNull"])
    func nominalSequenceDoesNotFabricateIterableRightReduction(_ member: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let sequence = defineSemanticSymbol(
            in: fixture, kind: .interface, fqName: ["kotlin", "sequences", "Sequence"]
        )
        let sequenceType = fixture.types.make(.classType(ClassType(
            classSymbol: sequence, args: [.invariant(fixture.types.intType)], nullability: .nonNull
        )))
        let typeParameter = defineSemanticSymbol(
            in: fixture, kind: .typeParameter, fqName: ["probe", "S"]
        )
        fixture.symbols.setTypeParameterUpperBounds([sequenceType], for: typeParameter)
        let boundedType = fixture.types.make(.typeParam(TypeParamType(
            symbol: typeParameter, nullability: .nonNull
        )))
        let range = makeRange()
        let callback = appendTypedExpr(.intLiteral(0, range), type: fixture.types.anyType, fixture: fixture)
        let callbackValue = fixture.kirArena.appendTemporary(type: fixture.types.anyType)
        let name = interner.intern(member)
        let lowerer = fixture.driver.callLowerer
        #expect(lowerer.isSequenceBoundTypeParameterType(boundedType, sema: fixture.sema, interner: interner))

        for receiverType in [sequenceType, boundedType] {
            let receiver = appendTypedExpr(.intLiteral(0, range), type: receiverType, fixture: fixture)
            // A generic collection marker must not override the known bound.
            fixture.bindings.markCollectionExpr(receiver)
            let receiverValue = fixture.kirArena.appendTemporary(type: receiverType)
            let result = fixture.kirArena.appendTemporary(type: fixture.types.intType)
            var instructions: [KIRInstruction] = []
            #expect(lowerer.lowerLegacySequenceIterableSingleArgFallback(
                receiverExpr: receiver, calleeName: name, args: [CallArgument(expr: callback)],
                sema: fixture.sema, arena: fixture.kirArena, interner: interner,
                isSourceBackedTerminalCall: false, loweredReceiverID: receiverValue,
                normalizedArgIDs: [callbackValue], result: result, instructions: &instructions
            ) == nil)
            #expect(instructions.isEmpty)
            #expect(lowerer.unresolvedSyntheticMemberCallee(
                memberName: name, receiverExpr: receiver, receiverType: receiverType,
                argumentCount: 1, sema: fixture.sema, interner: interner
            ) == nil)
        }

        let markedIterable = appendTypedExpr(.intLiteral(0, range), type: fixture.types.anyType, fixture: fixture)
        fixture.bindings.markCollectionExpr(markedIterable)
        let compatible = try #require(lowerer.unresolvedSyntheticMemberCallee(
            memberName: name, receiverExpr: markedIterable, receiverType: fixture.types.anyType,
            argumentCount: 1, sema: fixture.sema, interner: interner
        ))
        let abi = try #require(RuntimeABISpec.byName[interner.resolve(compatible)])
        #expect(abi.parameters.count == 4)
        #expect(abi.parameters.last?.isThrownResult == true)
    }

    @Test
    func unresolvedCollectionFallbackPreservesReceiverFamilyBoundaries() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let lowerer = fixture.driver.callLowerer
        let list = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["kotlin", "collections", "List"])
        let inheritedList = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["user", "InheritedList"])
        fixture.symbols.setDirectSupertypes([list], for: inheritedList)
        let set = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["kotlin", "collections", "Set"])
        let collection = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["kotlin", "collections", "Collection"])
        let array = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["kotlin", "Array"])
        let map = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["kotlin", "collections", "Map"])
        let sequence = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["kotlin", "sequences", "Sequence"])
        let namesake = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["user", "List"])
        for symbol in [list, inheritedList, set, collection, array, map, sequence, namesake] {
            let type = fixture.types.make(.classType(ClassType(
                classSymbol: symbol, args: [], nullability: .nonNull
            )))
            func route(_ member: String) -> InternedString? {
                lowerer.unresolvedCollectionMemberCallee(
                    memberName: interner.intern(member), receiverType: type,
                    sema: fixture.sema, interner: interner
                )
            }
            let collectionFamily = [list, inheritedList, set, collection].contains(symbol)
            let arrayOrCollection = collectionFamily || symbol == array
            for (names, supported) in [
                (["iterator", "requireNoNulls"], collectionFamily),
                (["firstNotNullOf", "firstNotNullOfOrNull"], arrayOrCollection),
            ] {
                let links = names.compactMap(route)
                if supported {
                    #expect(links.count == 2)
                    #expect(Set(links).count == 2)
                    #expect(links.allSatisfy { RuntimeABISpec.byName[interner.resolve($0)] != nil })
                } else {
                    #expect(links.isEmpty)
                }
            }
            for member in ["count", "size"] {
                for arity in [-1, 0, 1] {
                    let link = lowerer.unresolvedMapMemberCallee(
                        memberName: interner.intern(member), receiverType: type, argumentCount: arity,
                        sema: fixture.sema, interner: interner
                    )
                    #expect((link != nil) == (symbol == map && member == "count" && arity == 0))
                }
            }
        }
    }

    @Test
    func visibleRightReductionExtensionRetainsSelectedSymbol() throws {
        let ctx = try kirContext(from: """
        fun Sequence<Int>.reduceRight(operation: (Int, Int) -> Int): Int = operation(7, 3)
        fun ordinary(values: Sequence<Int>, operation: (Int, Int) -> Int): Int = values.reduceRight(operation)
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let selected = try findKIRFunction(named: "reduceRight", in: module, interner: ctx.interner)
        let body = try findKIRFunctionBody(named: "ordinary", in: module, interner: ctx.interner)
        #expect(body.contains {
            guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
            return symbol == selected.symbol
        })
    }

    @Test
    func syntheticCollectionRoutingKeepsSortedByAndSurfaceFamiliesDistinct() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let lowerer = fixture.driver.callLowerer
        let listLink = try #require(StdlibSurfaceSpec.collectionHOFMember(
            ownerKind: .list, memberName: "forEach", arity: 1
        )).runtimeLinkName
        let sequenceLink = try #require(StdlibSurfaceSpec.collectionHOFMember(
            ownerKind: .sequence, memberName: "count", arity: 0
        )).runtimeLinkName
        for (packageName, name) in [
            (["kotlin", "collections"], "List"),
            (["kotlin", "collections"], "Set"),
            (["kotlin", "collections"], "Collection"),
            (["kotlin", "collections"], "Iterable"),
            (["kotlin", "collections"], "Map"),
            (["kotlin", "sequences"], "Sequence"),
            (["kotlin"], "Array"),
            (["user"], "Unrelated"),
        ] {
            let symbol = defineSemanticSymbol(in: fixture, kind: .class, fqName: packageName + [name])
            let receiverType = fixture.types.make(.classType(ClassType(
                classSymbol: symbol, args: [], nullability: .nonNull
            )))
            let receiver = appendTypedExpr(.intLiteral(0, makeRange()), type: receiverType, fixture: fixture)
            func route(_ member: String, arity: Int) -> String? {
                lowerer.unresolvedSyntheticMemberCallee(
                    memberName: interner.intern(member), receiverExpr: receiver, receiverType: receiverType,
                    argumentCount: arity, sema: fixture.sema, interner: interner
                ).map { interner.resolve($0) }
            }
            let sortedBy = ["Set", "Collection", "Iterable"].contains(name)
            #expect(route("sortedBy", arity: 2) == (sortedBy ? RuntimeABISpec.listSortedBySpec.name : nil))
            if name != "Sequence" {
                #expect(route("sortedBy", arity: 1) == (sortedBy ? RuntimeABISpec.listSortedBySpec.name : nil))
            } else {
                let sequenceSortedBy = try #require(route("sortedBy", arity: 1))
                #expect(sequenceSortedBy != RuntimeABISpec.listSortedBySpec.name)
                #expect(RuntimeABISpec.byName[sequenceSortedBy] != nil)
            }
            #expect(route("forEach", arity: 1) == (name == "List" ? listLink : nil))
            #expect(route("count", arity: 0) == (["Sequence", "Iterable"].contains(name) ? sequenceLink : nil))
            #expect(route("unrelatedMember", arity: 1) == nil)
        }
    }
}
