#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct CoroutineReachabilityTests {
    @Test
    func leanBridgeHandlesEmptyGraphAndSelfLoop() throws {
        #expect(try #require(LeanParser.coroutineReachableBlockOrder([])) == [])
        #expect(try #require(LeanParser.coroutineReachableBlockOrder([[0]])) == [0])
        #expect(LeanParser.coroutineReachableBlockOrder([[1]]) == nil)
    }

    @Test
    func leanBridgeReturnsReachableBlocksInSourceOrderAcrossJoinAndLoop() throws {
        let successors = [[3, 1], [3], [2], [4, 4], [1]]
        let order = try #require(LeanParser.coroutineReachableBlockOrder(successors))

        #expect(order == [0, 1, 3, 4])
    }

    @Test
    func resumeLabelsFollowSourceOrderAndSkipUnreachableBlocks() {
        let callee = StringInterner().intern("suspendPoint")
        let suspendPoint = KIRInstruction.call(callee: callee, arguments: [], result: nil, canThrow: false)
        let condition = KIRExprID(rawValue: 0)
        let expected = KIRExprID(rawValue: 1)
        let body: [KIRInstruction] = [
            .jumpIfEqual(lhs: condition, rhs: expected, target: 30),
            suspendPoint,
            .jump(40),
            .label(20),
            suspendPoint,
            .returnUnit,
            .label(30),
            suspendPoint,
            .jump(40),
            .label(40),
            suspendPoint,
            .jumpIfEqual(lhs: condition, rhs: expected, target: 30),
            .returnUnit,
        ]
        let states = CoroutineLoweringPass().buildSuspendStateBlocks(
            originalBody: body,
            suspendFunctionSymbols: [],
            suspendFunctionNames: [callee],
            runtimeSuspendCallNames: []
        )

        #expect(states.map(\.resumeLabel) == [0, 1, 2, 3, 4, 5, 6, 7])
        #expect(states.map { $0.instructions.map(\.sourceIndex) } == [[0], [1], [2], [6, 7], [8], [9, 10], [11], [12]])
    }
}
#endif
