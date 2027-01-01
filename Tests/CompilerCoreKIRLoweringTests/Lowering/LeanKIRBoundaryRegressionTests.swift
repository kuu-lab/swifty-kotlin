@testable import CompilerCore
import Testing

@Suite
struct RuntimeArrayComponentPlanTests {
    @Test(arguments: [0, 1, 2, 3])
    func projectionDeterminesTheInnermostClassifier(projection: Int) {
        let fixture = Fixture()
        let string = fixture.sema.types.stringType
        let nullableString = fixture.sema.types.makeNullable(string)
        let candidates: [TypeArg] = [.invariant(nullableString), .out(nullableString), .in(nullableString), .star]
        let array = fixture.array(candidates[projection])
        let plan = fixture.plan(array)
        let innermost = projection < 2 ? string : fixture.sema.types.anyType
        #expect(plan.reifiedParameter == nil)
        #expect(plan.classifiers == [innermost, array])
        #expect(referenceArrayElementType(array, sema: fixture.sema, interner: fixture.interner)
            == (projection < 2 ? nullableString : innermost))
    }

    @Test
    func firstBoundAndNestedReifiedDescriptorUseTheSameWalk() throws {
        let fixture = Fixture()
        let (unboundedSymbol, unbounded) = fixture.parameter("Unbounded")
        let (symbol, type) = fixture.parameter("Element", reified: true)
        let array = fixture.array(.out(type))
        let string = fixture.sema.types.stringType
        let nullableString = fixture.sema.types.makeNullable(string)
        fixture.sema.symbols.setTypeParameterUpperBounds([nullableString, array], for: symbol)

        #expect(fixture.sema.symbols.typeParameterUpperBounds(for: unboundedSymbol).isEmpty)
        #expect(fixture.plan(unbounded).classifiers == [fixture.sema.types.anyType])
        let erased = fixture.plan(array)
        #expect(erased.reifiedParameter == nil)
        #expect(erased.classifiers == [string, array])

        let plan = fixture.plan(array, useReifiedToken: true)
        #expect(plan.reifiedParameter == symbol)
        #expect(plan.classifiers == [array])

        let parent = fixture.sema.symbols.define(
            kind: .interface, name: fixture.interner.intern("Cloneable"),
            fqName: [fixture.interner.intern("kotlin"), fixture.interner.intern("Cloneable")],
            declSite: nil, visibility: .public
        )
        fixture.sema.symbols.setDirectSupertypes([parent], for: fixture.arraySymbol)
        let arena = KIRArena()
        var instructions: [KIRInstruction] = []
        let result = runtimeArrayComponentTypeExpr(
            for: array, sema: fixture.sema, arena: arena, interner: fixture.interner, instructions: &instructions
        )
        let calls = instructions.compactMap { instruction -> (String, [KIRExprID], KIRExprID?)? in
            guard case let .call(_, callee, arguments, result, _, _, _, _) = instruction else { return nil }
            return (fixture.interner.resolve(callee), arguments, result)
        }
        #expect(calls.map { $0.0 } == [
            "__kk_ktype_component_descriptor", "__kk_type_register_iface", "__kk_array_component_type",
        ])
        try #require(calls.count == 3)
        let captured = try #require(calls[0].1.first)
        #expect(arena.expr(captured) == .symbolRef(SyntheticSymbolScheme.reifiedKTypeSymbol(for: symbol)))
        #expect(calls[2].1.last == calls[0].2)
        #expect(calls[2].2 == result)
    }

    @Test
    func callableBoundRowsStayLocalToTheirSelectedDeclaration() {
        let fixture = Fixture()
        let types = fixture.sema.types
        // Two independently imported signatures can encode the same
        // producer-local type parameter index with different upper bounds.
        let parameter = SymbolID(rawValue: -1_000_001)
        let second = SymbolID(rawValue: -1_000_002)
        let type = types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nonNull)))
        let secondType = types.make(.typeParam(TypeParamType(symbol: second, nullability: .nonNull)))
        let (owner, ownerType) = fixture.parameter("Owner")
        fixture.sema.symbols.setTypeParameterUpperBounds([types.intType], for: parameter)
        fixture.sema.symbols.setTypeParameterUpperBounds([types.stringType], for: owner)

        func signature(_ bounds: [[TypeID]], symbols: [SymbolID], ownerCount: Int = 0) -> FunctionSignature {
            FunctionSignature(
                parameterTypes: [type], returnType: types.unitType, valueParameterIsVararg: [true],
                typeParameterSymbols: symbols, typeParameterUpperBoundsList: bounds,
                classTypeParameterCount: ownerCount
            )
        }
        func plan(_ signature: FunctionSignature) -> [TypeID] {
            LeanParser.runtimeArrayComponentPlan(
                for: type, useReifiedToken: false, declaredCallableSignature: signature,
                sema: fixture.sema, interner: fixture.interner
            ).classifiers
        }
        let bounded = signature([[types.makeNullable(types.stringType), types.intType]], symbols: [parameter])
        let unbounded = signature([[]], symbols: [parameter])
        let transitive = signature([[secondType], [types.stringType]], symbols: [parameter, second])
        let nominalOwner = signature([[types.intType], [ownerType]], symbols: [owner, parameter], ownerCount: 1)
        #expect(plan(bounded) == [types.stringType])
        #expect(plan(unbounded) == [types.anyType])
        #expect(plan(transitive) == [types.stringType])
        #expect(plan(nominalOwner) == [types.stringType])
        #expect(plan(bounded) == [types.stringType])
        // Ordinary array construction still reads the existing symbol map.
        #expect(fixture.plan(type).classifiers == [types.intType])
    }

    @Test
    func repeatedParameterDiscardsPendingClassifiersAcrossDistinctTypeIDs() {
        let fixture = Fixture()
        let (symbol, parameter) = fixture.parameter("Element")
        let types = fixture.sema.types
        let captured = types.make(.typeParam(TypeParamType(
            symbol: symbol, capture: CapturedTypeBounds(identity: 1, lower: types.nothingType, upper: types.anyType)
        )))
        #expect(captured != parameter)

        let array = fixture.array(.out(captured))
        fixture.sema.symbols.setTypeParameterUpperBounds([array], for: symbol)

        let arena = KIRArena()
        var instructions: [KIRInstruction] = []
        let result = runtimeArrayComponentTypeExpr(
            for: parameter, sema: fixture.sema, arena: arena, interner: fixture.interner, instructions: &instructions
        )
        #expect(arena.expr(result) == .intLiteral(0))
        #expect(instructions == [.constValue(result: result, value: .intLiteral(0))])
    }

    @Test(arguments: [63, 64])
    func anUpperBoundAndItsNestedArraysShareTheDepthLimit(arrayCount: Int) {
        let fixture = Fixture()
        var nested = fixture.sema.types.stringType
        for _ in 0..<arrayCount {
            nested = fixture.array(.out(nested))
        }

        let plan = fixture.plan(nested)
        #expect(plan.classifiers.count == (arrayCount == 63 ? 64 : 0))

        let (symbol, parameter) = fixture.parameter("Bounded")
        fixture.sema.symbols.setTypeParameterUpperBounds([nested], for: symbol)
        let arena = KIRArena()
        var instructions: [KIRInstruction] = []
        let result = runtimeArrayComponentTypeExpr(
            for: parameter, sema: fixture.sema, arena: arena, interner: fixture.interner, instructions: &instructions
        )
        #expect(arena.expr(result) == .intLiteral(0))
        #expect(instructions == [.constValue(result: result, value: .intLiteral(0))])
    }

    private struct Fixture {
        let interner: StringInterner
        let sema: SemaModule
        let arraySymbol: SymbolID

        init() {
            let interner = StringInterner()
            let symbols = SymbolTable()
            self.interner = interner
            sema = SemaModule(
                symbols: symbols, types: TypeSystem(), bindings: BindingTable(),
                diagnostics: DiagnosticEngine(), interner: interner
            )
            arraySymbol = symbols.define(
                kind: .class, name: interner.intern("Array"),
                fqName: [interner.intern("kotlin"), interner.intern("Array")],
                declSite: nil, visibility: .public
            )
        }

        func array(_ projection: TypeArg) -> TypeID {
            sema.types.make(.classType(ClassType(classSymbol: arraySymbol, args: [projection], nullability: .nonNull)))
        }

        func parameter(_ name: String, reified: Bool = false) -> (SymbolID, TypeID) {
            let symbol = sema.symbols.define(
                kind: .typeParameter, name: interner.intern(name), fqName: [interner.intern(name)],
                declSite: nil, visibility: .public, flags: reified ? .reifiedTypeParameter : []
            )
            return (symbol, sema.types.make(.typeParam(TypeParamType(symbol: symbol, nullability: .nonNull))))
        }

        func plan(_ type: TypeID, useReifiedToken: Bool = false) -> LeanParser.RuntimeArrayComponentPlan {
            LeanParser.runtimeArrayComponentPlan(
                for: type, useReifiedToken: useReifiedToken, sema: sema, interner: interner
            )
        }
    }
}

@Suite("Comparable Char compareTo lowering planner")
struct ComparableCharCompareToPlannerTests {
    private typealias Planner = LeanComparableCharCompareToPlanner

    @Test
    func scalarInputPreservesAllReceiverShapesAndControlFlags() throws {
        let shapes: [Planner.ReceiverShape] = [.other, .directName, .nullAssertedName]
        for shape in shapes {
            for flags in 0 ..< 64 {
                let input = Planner.Input(
                    singleArgument: flags & 1 != 0, compareToName: flags & 2 != 0,
                    knownComparableCallee: flags & 4 != 0, receiverShape: shape,
                    receiverNonEscaping: flags & 8 != 0, safeCall: flags & 16 != 0,
                    receiverNullable: flags & 32 != 0
                )
                let eligible = input.singleArgument && input.compareToName && input.knownComparableCallee
                    && shape != .other && input.receiverNonEscaping
                let nullable = eligible && input.safeCall
                let decision = try #require(Planner.decision(input))
                #expect(decision.route == (eligible ? (nullable ? .nullMergedPrimitiveCompare : .directPrimitiveCompare) : .fallback))
                #expect(decision.unwrapsReceiver == (nullable && input.receiverNullable))
                #expect(decision.usesNullableResult == nullable)
                #expect(decision.defersArgumentEvaluation == nullable)
            }
        }
    }

    @Test("Each route and control bit decodes from the Lean decision")
    func routesAndControlsDecode() {
        var input = Planner.Input(
            singleArgument: true,
            compareToName: true,
            knownComparableCallee: true,
            receiverShape: .nullAssertedName,
            receiverNonEscaping: true,
            safeCall: true,
            receiverNullable: true
        )
        #expect(Planner.authoritativeDecision(input) == .init(
            route: .nullMergedPrimitiveCompare,
            unwrapsReceiver: true,
            usesNullableResult: true,
            defersArgumentEvaluation: true
        ))

        input.receiverShape = .directName
        input.safeCall = false
        #expect(Planner.authoritativeDecision(input) == .init(
            route: .directPrimitiveCompare,
            unwrapsReceiver: false,
            usesNullableResult: false,
            defersArgumentEvaluation: false
        ))

        input.receiverNonEscaping = false
        #expect(Planner.authoritativeDecision(input).route == .fallback)
    }

}

#if canImport(Testing)

@Suite("Sequence plus/minus rewrite planner")
struct SequencePlusMinusPlannerTests {
    private typealias Planner = LeanSequencePlusMinusRewritePlanner

    @Test
    func scalarInputPreservesEveryOperationArgumentAndTrackingCombination() {
        let expected: [(Planner.Operation, [Planner.Action])] = [
            (.plus, [.plusSingleElement, .plusCollection, .plusCollection, .plusCollection, .preserveSourceCall, .plusSingleElement]),
            (.plusElement, Array(repeating: .plusElement, count: 6)),
            (.minus, [.minusElement, .preserveSourceCall, .preserveSourceCall, .preserveSourceCall, .preserveSourceCall, .minusElement]),
            (.minusElement, Array(repeating: .minusElement, count: 6)),
        ]
        let arguments: [Planner.Argument] = [.element, .sequence, .list, .array, .set, .map]
        for (operation, actions) in expected {
            for (argument, trackedAction) in zip(arguments, actions) {
                for tracked in [false, true] {
                    for hasResult in [false, true] {
                        let plan = Planner.decide(
                            operation: operation, receiverIsTracked: tracked, argument: argument, hasResult: hasResult
                        )
                        let action = tracked ? trackedAction : .notApplicable
                        #expect(plan.action == action)
                        #expect(plan.tracksSequenceResult == (hasResult && action != .notApplicable && action != .preserveSourceCall))
                    }
                }
            }
        }
    }

    @Test("Untracked receivers are not rewritten and never track results")
    func untrackedReceiverIsNotApplicable() {
        let plan = Planner.decide(
            operation: .plus, receiverIsTracked: false, argument: .element, hasResult: true
        )
        #expect(plan.action == .notApplicable)
        #expect(!plan.tracksSequenceResult)
    }

    @Test("Tracked plus and minus overloads select expected rewrite actions and result tracking")
    func trackedOverloadsSelectExpectedActionsAndTracking() {
        let plusCollection = Planner.decide(
            operation: .plus, receiverIsTracked: true, argument: .list, hasResult: true
        )
        #expect(plusCollection.action == .plusCollection)
        #expect(plusCollection.tracksSequenceResult)

        let plusElement = Planner.decide(
            operation: .plusElement, receiverIsTracked: true, argument: .sequence, hasResult: false
        )
        #expect(plusElement.action == .plusElement)
        #expect(!plusElement.tracksSequenceResult)

        let minusCollection = Planner.decide(
            operation: .minus, receiverIsTracked: true, argument: .array, hasResult: true
        )
        #expect(minusCollection.action == .preserveSourceCall)
        #expect(!minusCollection.tracksSequenceResult)

        let minusElement = Planner.decide(
            operation: .minusElement, receiverIsTracked: true, argument: .element, hasResult: true
        )
        #expect(minusElement.action == .minusElement)
        #expect(minusElement.tracksSequenceResult)
    }
}
#endif

#if canImport(Testing)

@Suite
struct SequenceTerminalPlannerTests {
    typealias Planner = LeanSequenceTerminalPlanner
    typealias Receiver = Planner.Input.ReceiverRepresentation

    private func input(
        _ calleeName: String,
        declarationFQName: String? = nil,
        hasResolvedSymbol: Bool = false,
        isFunctionSymbol: Bool = false,
        sourceBackedSymbol: Bool = false,
        receiver: Receiver = .runtimeBox,
        argumentCount: Int = 1
    ) -> Planner.Input {
        Planner.Input(
            calleeName: calleeName,
            declarationFQName: declarationFQName,
            hasResolvedSymbol: hasResolvedSymbol,
            isFunctionSymbol: isFunctionSymbol,
            sourceBackedSymbol: sourceBackedSymbol,
            hasReceiver: argumentCount > 0,
            receiver: receiver,
            argumentCount: argumentCount
        )
    }

    @Test(arguments: [
        ("first", Planner.Terminal.first),
        ("firstOrNull", Planner.Terminal.firstOrNull),
        ("last", Planner.Terminal.last),
        ("lastOrNull", Planner.Terminal.lastOrNull),
        ("single", Planner.Terminal.single),
        ("singleOrNull", Planner.Terminal.singleOrNull),
        ("count", Planner.Terminal.count),
    ])
    func runtimeBoxTerminalsSelectTheirRuntimeCallee(name: String, terminal: Planner.Terminal) throws {
        for owner in ["kotlin.sequences", "kotlin.collections"] {
            let decision = try #require(Planner.decision(input(
                name,
                declarationFQName: "\(owner).\(name)",
                hasResolvedSymbol: true,
                isFunctionSymbol: true
            )))
            #expect(decision.action == .rewriteRuntimeCall)
            #expect(decision.terminal == terminal)
            #expect(terminal.runtimeCallee.hasPrefix("kk_sequence_"))
        }
    }

    @Test
    func unresolvedPlainNamesMatchAndLinkedSymbolsUseTheirDeclarationName() throws {
        let unresolved = try #require(Planner.decision(input("singleOrNull")))
        #expect(unresolved.action == .rewriteRuntimeCall)
        #expect(unresolved.terminal == .singleOrNull)

        let linked = try #require(Planner.decision(input(
            "kk_fn_single_opaque_link_name",
            declarationFQName: "kotlin.sequences.single",
            hasResolvedSymbol: true,
            isFunctionSymbol: true
        )))
        #expect(linked.action == .rewriteRuntimeCall)
        #expect(linked.terminal == .single)
    }

    @Test(arguments: ["first", "firstOrNull", "last", "lastOrNull", "single", "singleOrNull", "count"])
    func predicateOverloadsKeepTheirSourceImplementation(name: String) throws {
        let decision = try #require(Planner.decision(input(name, argumentCount: 2)))
        #expect(decision.action == .keepSourceImplementation)
        #expect(decision.terminal != nil)
    }

    @Test
    func nonBoxSourceBackedCallsAndNonSequenceReceiversStayOnTheSourcePath() throws {
        for receiver in [Receiver.sourceObject, .unknown, .notSequence] {
            let decision = try #require(Planner.decision(input(
                "first",
                declarationFQName: "kotlin.sequences.first",
                hasResolvedSymbol: true,
                isFunctionSymbol: true,
                sourceBackedSymbol: true,
                receiver: receiver
            )))
            #expect(decision.action == .preserveSourceCall)
        }

        let sourceObject = try #require(Planner.decision(input(
            "single",
            declarationFQName: "kotlin.sequences.single",
            hasResolvedSymbol: true,
            isFunctionSymbol: true,
            receiver: .sourceObject
        )))
        #expect(sourceObject.action == .keepSourceImplementation)
    }

    @Test(arguments: [
        ("app.first", true),
        ("kotlin.sequences.first", false),
    ])
    func resolvedNonStdlibOrNonFunctionNamesDoNotUseTheBareCallee(
        declarationFQName: String,
        isFunctionSymbol: Bool
    ) throws {
        let decision = try #require(Planner.decision(input(
            "first",
            declarationFQName: declarationFQName,
            hasResolvedSymbol: true,
            isFunctionSymbol: isFunctionSymbol
        )))
        #expect(decision.action == .unmatched)
        #expect(decision.terminal == nil)
    }
}
#endif
