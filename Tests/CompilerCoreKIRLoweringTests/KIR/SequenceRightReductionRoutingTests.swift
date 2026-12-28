import Testing
import RuntimeABI
@testable import CompilerCore
@testable import CompilerTestSupport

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
