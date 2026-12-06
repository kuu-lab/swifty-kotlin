#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct JVMCollectionAggregatePlanTests {
    private func baseFacts(
        operation: JVMCollectionAggregateOperation = .sum
    ) -> JVMCollectionAggregateFacts {
        JVMCollectionAggregateFacts(
            operation: operation,
            typeOwner: .unavailable,
            expressionOwner: .iterable,
            argumentCount: 0,
            firstArgumentIsSpread: false,
            isExtension: false,
            projection: .invariant,
            elementType: .int,
            elementNullability: .nonNull,
            primitiveNullability: .nonNull,
            callbackShape: .unavailable
        )
    }

    private func rejected(
        _ reason: JVMCollectionAggregateRejection,
        callbackRejected: Bool = false
    ) -> JVMCollectionAggregatePlan {
        JVMCollectionAggregatePlan(
            selection: .none,
            elementType: nil,
            accumulatorType: nil,
            usesCounter: false,
            emptyAverageIsNaN: false,
            rejection: reason,
            callbackRejected: callbackRejected
        )
    }

    private func selectedNumeric(
        element: JVMCollectionAggregateElementKind,
        accumulator: JVMCollectionAggregateNumericType,
        usesCounter: Bool,
        emptyAverageIsNaN: Bool
    ) -> JVMCollectionAggregatePlan {
        JVMCollectionAggregatePlan(
            selection: .numericAggregate,
            elementType: element,
            accumulatorType: accumulator,
            usesCounter: usesCounter,
            emptyAverageIsNaN: emptyAverageIsNaN,
            rejection: .none,
            callbackRejected: false
        )
    }

    private func legacy(_ facts: JVMCollectionAggregateFacts) -> JVMCollectionAggregatePlan {
        if facts.operation == .runningReduce {
            guard facts.argumentCount == 1 else { return rejected(.invalidArgumentCount) }
            guard !facts.firstArgumentIsSpread else { return rejected(.spreadArgument) }
            guard [.iterable, .collection, .list, .set, .arrayList].contains(facts.typeOwner) else {
                return rejected(.unsupportedOwner)
            }
            guard !facts.isExtension else { return rejected(.extensionCall) }
            return JVMCollectionAggregatePlan(
                selection: .runningReduce,
                elementType: nil,
                accumulatorType: nil,
                usesCounter: false,
                emptyAverageIsNaN: false,
                rejection: .none,
                callbackRejected: facts.callbackShape != .binary
            )
        }

        guard facts.operation == .sum || facts.operation == .average else {
            return rejected(.unsupportedOperation)
        }
        guard facts.argumentCount == 0 else { return rejected(.invalidArgumentCount) }
        let iterableOwner = [.iterable, .collection, .list, .set, .arrayList].contains(facts.expressionOwner)
        let intRangeOwner = facts.expressionOwner == .intRange || facts.expressionOwner == .intProgression
        guard iterableOwner || facts.operation == .average && intRangeOwner else {
            return rejected(.unsupportedOwner)
        }

        let element: JVMCollectionAggregateElementKind
        if intRangeOwner {
            element = .int
        } else {
            switch facts.projection {
            case .unavailable:
                return rejected(.missingElementType)
            case .input, .star:
                return rejected(.rejectedProjection)
            case .invariant, .out:
                break
            }
            guard facts.elementNullability == .nonNull else { return rejected(.nullableElement) }
            guard let projectedElement = facts.elementType else { return rejected(.nonPrimitiveElement) }
            guard facts.primitiveNullability == .nonNull else { return rejected(.nullableElement) }
            element = projectedElement
        }

        if facts.operation == .average {
            guard [.byte, .short, .int, .long, .float, .double].contains(element) else {
                return rejected(.unsupportedElementType)
            }
            return selectedNumeric(
                element: element,
                accumulator: .double,
                usesCounter: true,
                emptyAverageIsNaN: true
            )
        }

        switch element {
        case .byte, .short, .int:
            return selectedNumeric(element: element, accumulator: .int, usesCounter: false, emptyAverageIsNaN: false)
        case .long:
            return selectedNumeric(element: element, accumulator: .long, usesCounter: false, emptyAverageIsNaN: false)
        case .float:
            return selectedNumeric(element: element, accumulator: .float, usesCounter: false, emptyAverageIsNaN: false)
        case .double:
            return selectedNumeric(element: element, accumulator: .double, usesCounter: false, emptyAverageIsNaN: false)
        case .ubyte, .ushort, .uint:
            return selectedNumeric(element: element, accumulator: .uint, usesCounter: false, emptyAverageIsNaN: false)
        case .ulong:
            return selectedNumeric(element: element, accumulator: .ulong, usesCounter: false, emptyAverageIsNaN: false)
        case .char, .boolean:
            return rejected(.unsupportedElementType)
        }
    }

    @Test
    func sumSelectsProductionElementAndAccumulatorTypes() throws {
        let expectations: [(JVMCollectionAggregateElementKind, JVMCollectionAggregateNumericType)] = [
            (.byte, .int), (.short, .int), (.int, .int), (.long, .long),
            (.float, .float), (.double, .double), (.ubyte, .uint),
            (.ushort, .uint), (.uint, .uint), (.ulong, .ulong),
        ]
        for (element, accumulator) in expectations {
            var facts = baseFacts()
            facts.elementType = element
            let plan = try #require(LeanJVMCollectionAggregatePlanner.plan(facts))
            #expect(plan.selection == .numericAggregate)
            #expect(plan.elementType == element)
            #expect(plan.accumulatorType == accumulator)
            #expect(!plan.usesCounter)
            #expect(!plan.emptyAverageIsNaN)
            #expect(plan.rejection == .none)
        }
    }

    @Test
    func productionEmissionPlanUsesLeanAccumulatorAndCounterDecisions() throws {
        var shortSum = baseFacts()
        shortSum.elementType = .short
        let sumPlan = try #require(LeanJVMCollectionAggregatePlanner.plan(shortSum))
        let sumEmission = try #require(JVMCollectionAggregateEmissionPlan(plan: sumPlan))
        #expect(sumEmission.elementType == .short)
        #expect(sumEmission.accumulatorType == .int)
        #expect(!sumEmission.usesCounter)
        if case .int(0) = sumEmission.initialAccumulator {
        } else {
            Issue.record("Short sum must initialize the production accumulator with JVM int zero.")
        }

        let averagePlan = try #require(LeanJVMCollectionAggregatePlanner.plan(baseFacts(operation: .average)))
        let averageEmission = try #require(JVMCollectionAggregateEmissionPlan(plan: averagePlan))
        #expect(averageEmission.accumulatorType == .double)
        #expect(averageEmission.usesCounter)
        #expect(averageEmission.emptyAverageIsNaN)
        if case .double(0) = averageEmission.initialAccumulator {
        } else {
            Issue.record("Average must initialize the production accumulator with JVM double zero.")
        }
    }

    @Test
    func averageUsesDoubleCounterAndEmptyNaN() throws {
        for element in [JVMCollectionAggregateElementKind.byte, .short, .int, .long, .float, .double] {
            var facts = baseFacts(operation: .average)
            facts.elementType = element
            let plan = try #require(LeanJVMCollectionAggregatePlanner.plan(facts))
            #expect(plan.elementType == element)
            #expect(plan.accumulatorType == .double)
            #expect(plan.usesCounter)
            #expect(plan.emptyAverageIsNaN)
        }
    }

    @Test
    func ownerSelectionSeparatesIterableAndIntRangeRules() throws {
        for owner in [JVMCollectionAggregateOwner.iterable, .collection, .list, .set, .arrayList] {
            var facts = baseFacts()
            facts.expressionOwner = owner
            #expect(try #require(LeanJVMCollectionAggregatePlanner.plan(facts)).selection == .numericAggregate)
        }
        for owner in [JVMCollectionAggregateOwner.intRange, .intProgression] {
            var averageFacts = baseFacts(operation: .average)
            averageFacts.expressionOwner = owner
            averageFacts.projection = .unavailable
            averageFacts.elementType = nil
            let averagePlan = try #require(LeanJVMCollectionAggregatePlanner.plan(averageFacts))
            #expect(averagePlan.selection == .numericAggregate)
            #expect(averagePlan.elementType == .int)
            #expect(averagePlan.accumulatorType == .double)

            var sumFacts = baseFacts()
            sumFacts.expressionOwner = owner
            #expect(try #require(LeanJVMCollectionAggregatePlanner.plan(sumFacts)).rejection == .unsupportedOwner)
        }
    }

    @Test
    func runningReduceUsesTypeOwnerArgumentsAndExtensionGate() throws {
        var facts = baseFacts(operation: .runningReduce)
        facts.typeOwner = .iterable
        facts.expressionOwner = .other
        facts.argumentCount = 1
        facts.callbackShape = .binary
        let selected = try #require(LeanJVMCollectionAggregatePlanner.plan(facts))
        #expect(selected.selection == .runningReduce)
        #expect(!selected.callbackRejected)

        facts.argumentCount = 0
        #expect(try #require(LeanJVMCollectionAggregatePlanner.plan(facts)).rejection == .invalidArgumentCount)
        facts.argumentCount = 1
        facts.firstArgumentIsSpread = true
        #expect(try #require(LeanJVMCollectionAggregatePlanner.plan(facts)).rejection == .spreadArgument)
        facts.firstArgumentIsSpread = false
        facts.isExtension = true
        #expect(try #require(LeanJVMCollectionAggregatePlanner.plan(facts)).rejection == .extensionCall)
        facts.isExtension = false
        facts.typeOwner = .intRange
        #expect(try #require(LeanJVMCollectionAggregatePlanner.plan(facts)).rejection == .unsupportedOwner)
    }

    @Test
    func callbackShapeIsReportedWithoutChangingSelection() throws {
        var facts = baseFacts(operation: .runningReduce)
        facts.typeOwner = .iterable
        facts.argumentCount = 1
        for shape in [JVMCollectionAggregateCallbackShape.binary, .otherArity, .notFunction, .unavailable] {
            facts.callbackShape = shape
            let plan = try #require(LeanJVMCollectionAggregatePlanner.plan(facts))
            #expect(plan.selection == .runningReduce)
            #expect(plan.callbackRejected == (shape != .binary))
        }
    }

    @Test
    func leanPlanMatchesLegacyDecisionMatrix() throws {
        let elements: [JVMCollectionAggregateElementKind?] = [nil, .byte, .int, .ubyte, .char, .boolean]
        let nullabilities: [JVMCollectionAggregateNullability] = [.nonNull, .nullable]
        for operation in [JVMCollectionAggregateOperation.unknown, .sum, .average] {
            for owner in [JVMCollectionAggregateOwner.unavailable, .iterable, .collection, .list, .set, .arrayList, .intRange, .intProgression, .other] {
                for projection in [JVMCollectionAggregateProjection.unavailable, .invariant, .out, .input, .star] {
                    for element in elements {
                        for nullability in nullabilities {
                            for argumentCount in [0, 1] {
                                var facts = baseFacts(operation: operation)
                                facts.expressionOwner = owner
                                facts.argumentCount = argumentCount
                                facts.projection = projection
                                facts.elementType = element
                                facts.elementNullability = nullability
                                facts.primitiveNullability = nullability
                                let actual = try #require(LeanJVMCollectionAggregatePlanner.plan(facts))
                                #expect(actual == legacy(facts), "\(facts)")
                            }
                        }
                    }
                }
            }
        }

        for typeOwner in [JVMCollectionAggregateOwner.unavailable, .iterable, .collection, .list, .set, .arrayList, .intRange, .intProgression, .other] {
            for argumentCount in [0, 1, 2] {
                for spread in [false, true] {
                    for isExtension in [false, true] {
                        for callbackShape in [JVMCollectionAggregateCallbackShape.unavailable, .binary, .otherArity, .notFunction] {
                            var facts = baseFacts(operation: .runningReduce)
                            facts.typeOwner = typeOwner
                            facts.argumentCount = argumentCount
                            facts.firstArgumentIsSpread = spread
                            facts.isExtension = isExtension
                            facts.callbackShape = callbackShape
                            let actual = try #require(LeanJVMCollectionAggregatePlanner.plan(facts))
                            #expect(actual == legacy(facts), "\(facts)")
                        }
                    }
                }
            }
        }
    }
}
#endif
