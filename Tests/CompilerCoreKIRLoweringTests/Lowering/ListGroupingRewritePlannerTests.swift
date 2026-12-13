#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct ListGroupingRewritePlannerTests {
    @Test
    func groupBySingleSelectorPlansItsDefaultEnvironmentAndMapTrackingOrder() throws {
        let plan = try #require(ListGroupingRewritePlan.make(
            callee: .groupBy,
            argumentCount: 2,
            receiverIsList: true,
            hasDestination: true
        ))

        #expect(plan.target == .groupBy)
        #expect(plan.arguments == [.source(0), .source(1), .zero])
        if case .map = plan.resultKind {} else { Issue.record("groupBy result must be tracked as a map") }
        #expect(plan.postCallSteps == [.trackDestinationAsMap, .trackCallResultAsMap, .copyToDestination])
    }

    @Test
    func dualSelectorPreservesSelectorEnvironmentAndFillsOnlyMissingValueEnvironment() throws {
        let plan = try #require(ListGroupingRewritePlan.make(
            callee: .groupBy,
            argumentCount: 4,
            receiverIsList: true,
            hasDestination: true
        ))

        #expect(plan.target == .groupByTransform)
        #expect(plan.arguments == [.source(0), .source(1), .source(2), .source(3), .zero])
        #expect(plan.postCallSteps == [.trackDestinationAsMap, .trackCallResultAsMap, .copyToDestination])
    }

    @Test
    func associateBySingleSelectorKeepsItsCapturedEnvironment() throws {
        let plan = try #require(ListGroupingRewritePlan.make(
            callee: .associateBy,
            argumentCount: 3,
            receiverIsList: true,
            hasDestination: true
        ))

        #expect(plan.target == .associateBy)
        #expect(plan.arguments == [.source(0), .source(1), .source(2)])
        if case .map = plan.resultKind {} else { Issue.record("associateBy result must be tracked as a map") }
        #expect(plan.postCallSteps == [.trackDestinationAsMap, .trackCallResultAsMap, .copyToDestination])
    }

    @Test
    func associateByDualSelectorKeepsBothEnvironmentArgumentsWithoutDestinationTracking() throws {
        let plan = try #require(ListGroupingRewritePlan.make(
            callee: .associateBy,
            argumentCount: 5,
            receiverIsList: true,
            hasDestination: false
        ))

        #expect(plan.target == .associateByTransform)
        #expect(plan.arguments == [.source(0), .source(1), .source(2), .source(3), .source(4)])
        #expect(plan.postCallSteps.isEmpty)
    }

    @Test(arguments: [1, 6])
    func unsupportedSelectorAritiesDoNotRewrite(argumentCount: Int) {
        #expect(ListGroupingRewritePlan.make(
            callee: .associateBy,
            argumentCount: argumentCount,
            receiverIsList: true,
            hasDestination: true
        ) == nil)
    }

    @Test
    func nonListReceiverDoesNotRewrite() {
        #expect(ListGroupingRewritePlan.make(
            callee: .groupBy,
            argumentCount: 3,
            receiverIsList: false,
            hasDestination: true
        ) == nil)
    }
}
#endif
