#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct JVMSequenceAggregatePlanTests {
    @Test
    func sumSelectsTheAccumulatorAndResultType() throws {
        let cases: [(JVMSequenceAggregateElementKind, JVMSequenceAggregateNumericType)] = [
            (.byte, .int), (.short, .int), (.int, .int), (.long, .long),
            (.float, .float), (.double, .double), (.ubyte, .uint),
            (.ushort, .uint), (.uint, .uint), (.ulong, .ulong),
        ]
        for (element, expectedType) in cases {
            let plan = try #require(LeanJVMSequenceAggregatePlanner.plan(
                member: "sum", projection: .typed, element: element
            ))
            #expect(plan.resultType == expectedType)
            #expect(plan.accumulatorType == expectedType)
            #expect(!plan.usesCounter)
            #expect(!plan.emptyAverageIsNaN)
        }
    }

    @Test
    func averageUsesDoubleCounterAndNanForEmptyInput() throws {
        let elements: [JVMSequenceAggregateElementKind] = [.byte, .short, .int, .long, .float, .double]
        for element in elements {
            let plan = try #require(LeanJVMSequenceAggregatePlanner.plan(
                member: "average", projection: .typed, element: element
            ))
            #expect(plan.resultType == .double)
            #expect(plan.accumulatorType == .double)
            #expect(plan.usesCounter)
            #expect(plan.emptyAverageIsNaN)
        }
    }

    @Test
    func invalidProjectionsAndElementTypesAreRejected() {
        #expect(LeanJVMSequenceAggregatePlanner.plan(
            member: "sum", projection: .star, element: .int
        ) == nil)
        #expect(LeanJVMSequenceAggregatePlanner.plan(
            member: "sum", projection: .typed, element: .char
        ) == nil)
        #expect(LeanJVMSequenceAggregatePlanner.plan(
            member: "sum", projection: .typed, element: .boolean
        ) == nil)
        #expect(LeanJVMSequenceAggregatePlanner.plan(
            member: "average", projection: .typed, element: .uint
        ) == nil)
        #expect(LeanJVMSequenceAggregatePlanner.plan(
            member: "sum", projection: .typed, element: .unsupported
        ) == nil)
        #expect(LeanJVMSequenceAggregatePlanner.plan(
            member: "min", projection: .typed, element: .int
        ) == nil)
    }
}
#endif
