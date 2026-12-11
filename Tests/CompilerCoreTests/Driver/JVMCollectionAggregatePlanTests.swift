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
}
#endif
