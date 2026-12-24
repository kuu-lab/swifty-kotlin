#if canImport(Testing)
@testable import CompilerCore
import Testing

// Exercise the production Lean boundary without loading bundled Kotlin declarations.
// The full source/metadata integration regressions stay in the nightly sema scope.
@Suite
struct LeanFFIStdlibIndependentTests {
    @Test
    func foldAccumulatorRetriesOnlyClosedExpectedNominalTypes() throws {
        let cases: [([UInt8], UInt64, Bool, Bool)] = [
            ([1, 2, 1, 0], 2, false, true),
            ([1, 0, 1, 0], 2, false, false),
            ([1, 2, 1, 2], 2, false, false),
            ([1, 2, 1, 0], 2, true, false),
            ([0, 2, 1, 0], 2, false, false),
            ([1, 2, 0, 0], 2, false, false),
        ]
        for (kinds, start, hasParameter, expected) in cases {
            let result = try #require(LeanParser.runScan(FoldAccumulatorInput(
                kinds: kinds, expectedStart: start, expectedHasTypeParameter: hasParameter
            )))
            #expect(result.retryWithExpected == expected)
        }

        let inputs = [
            FoldContextualInitialInput(hasError: false, isSubtype: true),
            FoldContextualInitialInput(hasError: true, isSubtype: true),
            FoldContextualInitialInput(hasError: false, isSubtype: false),
            FoldContextualInitialInput(hasError: true, isSubtype: false),
        ]
        let results = try #require(LeanParser.runWordBatch(inputs))
        #expect(results.map(\.acceptContextual) == [true, false, false, false])
    }

    @Test
    func generatedMemberTransformKeepsCandidateOrderAndInvalidOperationSentinel() throws {
        let sequence = LeanMemberTransformInference.flatMapCandidates(
            expectedUseful: true, expectedSequence: true, iterableAvailable: true, sequenceAvailable: true
        )
        let iterable = LeanMemberTransformInference.flatMapCandidates(
            expectedUseful: true, expectedSequence: false, iterableAvailable: true, sequenceAvailable: true
        )
        let fallback = LeanMemberTransformInference.flatMapCandidates(
            expectedUseful: false, expectedSequence: true, iterableAvailable: true, sequenceAvailable: true
        )
        #expect(sequence == [.flatMapSequenceNonNull, .flatMapIterableNonNull, .flatMapAny])
        #expect(iterable == [.flatMapIterableNonNull, .flatMapSequenceNonNull, .flatMapAny])
        #expect(fallback == [.flatMapAny])
        let invalid = LeanParser.memberTransformInference(
            operation: 255, expectedUseful: 1, expectedSequence: 1, iterableAvailable: 1,
            sequenceAvailable: 1, isFallback: 0, emittedError: 0
        )
        #expect(invalid == .max)
        let scalar = try #require(MemberTransformInferencePlanScalar(resolve: LeanParser.resolveFeatureSymbol))
        let wireResult = scalar.call(MemberTransformInferencePlanInput(
            operation: 255, expectedUseful: 1, expectedSequence: 1, iterableAvailable: 1,
            sequenceAvailable: 1, isFallback: 0, emittedError: 0
        ))
        #expect(wireResult?.packedPlan == UInt32.max)
        #expect(MemberTransformInferencePlanScalar(resolve: { _ in nil }) == nil)
    }

    @Test
    func firstNotNullTransformUsesExpectedCandidateBeforeFallback() {
        #expect(LeanMemberTransformInference.firstNotNullCandidates(expectedUseful: true)
            == [.firstNotNullNullableExpected, .firstNotNullFallback])
        #expect(LeanMemberTransformInference.firstNotNullCandidates(expectedUseful: false)
            == [.firstNotNullFallback])
        #expect(LeanMemberTransformInference.attemptAction(emittedError: false, isFallback: false) == .accept)
        #expect(LeanMemberTransformInference.attemptAction(emittedError: true, isFallback: false) == .rollback)
        #expect(LeanMemberTransformInference.attemptAction(emittedError: true, isFallback: true) == .accept)
    }

    @Test
    func callsInPlacePromotionUsesGuaranteedInvocationsAndRejectsSafeCalls() throws {
        let exact = SymbolID(rawValue: 1)
        let atLeast = SymbolID(rawValue: 2)
        let atMost = SymbolID(rawValue: 3)
        let unknown = SymbolID(rawValue: 4)
        let first = SymbolID(rawValue: 11)
        let second = SymbolID(rawValue: 12)
        let rejected = SymbolID(rawValue: 13)
        let effects = [
            ContractCallsInPlaceEffect(parameterSymbol: exact, kind: .exactlyOnce),
            ContractCallsInPlaceEffect(parameterSymbol: atLeast, kind: .atLeastOnce),
            ContractCallsInPlaceEffect(parameterSymbol: atMost, kind: .atMostOnce),
            ContractCallsInPlaceEffect(parameterSymbol: unknown, kind: .unknown),
        ]
        let parameters = [exact, atLeast, atMost, unknown]
        let mapping = [0: 1, 1: 0, 2: 2, 3: 3]
        let initialized = [[first, second], [first], [rejected], [rejected]]
        let promoted = LeanParser.callsInPlacePromotionCandidates(
            isSafeCall: false, parameterSymbols: parameters, parameterMapping: mapping,
            effects: effects, initializedByArgument: initialized
        )
        #expect(Set(promoted) == [first, second])
        #expect(promoted.count == 2)
        #expect(LeanParser.callsInPlacePromotionCandidates(
            isSafeCall: true, parameterSymbols: parameters, parameterMapping: mapping,
            effects: effects, initializedByArgument: initialized
        ).isEmpty)

        let evidence: [(Bool, Bool, Bool, Bool, Bool)] = [
            (false, true, true, true, false),
            (true, false, false, true, true),
            (true, true, true, false, true),
            (true, true, false, false, false),
            (true, false, true, false, false),
        ]
        for (parameter, inline, nonLocal, contract, expected) in evidence {
            let result = try #require(LeanParser.bindings?.scalars.inPlaceParameter.call(InPlaceParameterInput(
                hasParameter: parameter, isInline: inline, allowsNonLocalReturn: nonLocal,
                hasCallsInPlaceEffect: contract
            )))
            #expect(result.isInPlace == expected)
        }
    }

    @Test
    func arrayConstructorDispatchPreservesShadowingAndAliasTargets() throws {
        let planner = LeanArrayConstructorTargetPlanner.self
        guard case .noMatch = planner.select(
            calleeName: "IntArray", scopeFirstNamespaces: ["local"], visibleDeclarationKinds: [0]
        ) else { Issue.record("Local array declaration should shadow builtin"); return }
        guard case .noMatch = planner.select(
            calleeName: "Values", scopeFirstNamespaces: ["local", "local"], visibleDeclarationKinds: [3, 1]
        ) else { Issue.record("Visible function must block array alias interception"); return }
        guard case .builtin(.intArray) = planner.select(
            calleeName: "IntArray", scopeFirstNamespaces: ["kotlin"], visibleDeclarationKinds: [2]
        ) else { Issue.record("Expected the builtin primitive array"); return }
        guard case .aliases(let indices) = planner.select(
            calleeName: "Values", scopeFirstNamespaces: ["local", "local"], visibleDeclarationKinds: [0, 3]
        ) else { Issue.record("Expected visible alias selection"); return }
        #expect(indices == [1])
        let generic = try #require(planner.planAlias(
            isClassType: true, isNonNull: true, fqName: ["kotlin", "Array"], symbolName: "Array",
            firstArgument: .value(typeParameterSymbol: nil), typeParameterSymbols: []
        ))
        #expect(generic.arrayKind == .array)
        guard case .expanded = generic.elementType else { Issue.record("Expected expanded generic type"); return }
        let primitive = try #require(planner.planAlias(
            isClassType: true, isNonNull: true, fqName: ["kotlin", "IntArray"], symbolName: "IntArray",
            firstArgument: .none, typeParameterSymbols: []
        ))
        #expect(primitive.arrayKind == .intArray)
        guard case .none = primitive.elementType else { Issue.record("Primitive array has no element argument"); return }
    }

    @Test
    func comparisonDispatchRetainsEveryPrimitiveFixedArityKind() {
        typealias Op = LeanBindings.StdlibComparisonCall.Operation
        typealias Numeric = LeanBindings.StdlibComparisonCall.NumericType
        typealias Kind = LeanBindings.StdlibComparisonCall.Kind
        let cases: [(Op, Numeric, Kind, Kind)] = [
            (.maxOf, .int, .maxOfInt, .maxOfInt3),
            (.maxOf, .long, .maxOfLong, .maxOfLong3),
            (.maxOf, .double, .maxOfDouble, .maxOfDouble3),
            (.maxOf, .float, .maxOfFloat, .maxOfFloat3),
            (.minOf, .int, .minOfInt, .minOfInt3),
            (.minOf, .long, .minOfLong, .minOfLong3),
            (.minOf, .double, .minOfDouble, .minOfDouble3),
            (.minOf, .float, .minOfFloat, .minOfFloat3),
            (.minOf, .byte, .minOfByte, .minOfByte3),
            (.minOf, .short, .minOfShort, .minOfShort3),
        ]
        for (operation, numeric, binary, ternary) in cases {
            for (arity, expected) in [(UInt64(2), binary), (UInt64(3), ternary)] {
                #expect(LeanParser.classifyStdlibComparisonCall(StdlibComparisonCallInput(
                    shadowed: false, hasStdlibCandidate: true, hasOtherTopLevelCandidate: false,
                    operation: operation, numericType: numeric, arity: arity
                )) == expected)
            }
        }
        for (shadowed, hasStdlib, other, arity) in [
            (true, true, false, UInt64(2)), (false, false, false, UInt64(2)),
            (false, true, true, UInt64(2)), (false, true, false, UInt64(1))
        ] {
            #expect(LeanParser.classifyStdlibComparisonCall(StdlibComparisonCallInput(
                shadowed: shadowed, hasStdlibCandidate: hasStdlib, hasOtherTopLevelCandidate: other,
                operation: .maxOf, numericType: .int, arity: arity
            )) == nil)
        }
    }

    @Test
    func contractImplicationsPreserveReturnConditionMappingAndReceiver() throws {
        let first = ExprID(rawValue: 1)
        let second = ExprID(rawValue: 2)
        let receiver = ExprID(rawValue: 3)
        let targetType = TypeID(rawValue: 4)
        let effects = [
            ContractImplicationEffect(parameterIndex: 0, returnCondition: .returnsTrue, argumentCondition: .nonNull),
            ContractImplicationEffect(parameterIndex: 1, returnCondition: .returnsFalse, argumentCondition: .booleanFalse),
            ContractImplicationEffect(target: .extensionReceiver, returnCondition: .returnsNotNull,
                                      argumentCondition: .isType, targetType: targetType),
            ContractImplicationEffect(parameterIndex: 0, returnCondition: .normally, argumentCondition: .booleanTrue),
        ]
        let arguments = [CallArgument(expr: first), CallArgument(expr: second)]
        let onTrue = try #require(LeanParser.contractImplicationPlan(
            effects: effects, result: .returnsTrue, arguments: arguments,
            parameterMapping: [0: 1, 1: 0], receiver: receiver, hasReceiverType: true
        ))
        #expect(onTrue.map { $0.argument } == [second, receiver, second])
        if onTrue.count == 3 {
            guard case .nonNull = onTrue[0].narrowing,
                  case .isType(let actual) = onTrue[1].narrowing,
                  case .booleanTrue = onTrue[2].narrowing
            else { Issue.record("Unexpected contract narrowing order"); return }
            #expect(actual == targetType)
        }
        let onFalse = try #require(LeanParser.contractImplicationPlan(
            effects: effects, result: .returnsFalse, arguments: arguments,
            parameterMapping: [0: 1, 1: 0], receiver: nil, hasReceiverType: true
        ))
        #expect(onFalse.map { $0.argument } == [first, second])
        if onFalse.count == 2 {
            guard case .booleanFalse = onFalse[0].narrowing,
                  case .booleanTrue = onFalse[1].narrowing
            else { Issue.record("Expected false and normal-return narrowings"); return }
        }
        let onNull = try #require(LeanParser.contractImplicationPlan(
            effects: effects, result: .returnsNull, arguments: arguments,
            parameterMapping: [0: 1, 1: 0], receiver: receiver, hasReceiverType: true
        ))
        #expect(onNull.map { $0.argument } == [second])
        if let operation = onNull.first {
            guard case .booleanTrue = operation.narrowing else {
                Issue.record("Only normal-return narrowing should apply"); return
            }
        }
    }
}
#endif
