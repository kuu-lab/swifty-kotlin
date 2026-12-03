#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct ControlFlowBlockPlannerTests {
    private struct BlockShape: Equatable {
        let instructions: [Int]
        let successors: [Int]
    }

    private func shapes(_ blocks: [CoroutineLoweringPass.CFGBlock]) -> [BlockShape] {
        blocks.map { block in
            BlockShape(instructions: block.instructions.map(\.sourceIndex), successors: block.successors)
        }
    }

    private func expr(_ value: Int32) -> KIRExprID {
        KIRExprID(rawValue: value)
    }

    @Test
    func emptyInputHasNoBlocks() {
        #expect(CoroutineLoweringPass().buildControlFlowBlocks([]).isEmpty)
    }

    @Test
    func conditionalBranchUsesTargetThenFallthroughOrder() {
        let blocks = CoroutineLoweringPass().buildControlFlowBlocks([
            .jumpIfEqual(lhs: expr(1), rhs: expr(2), target: 10),
            .nop,
            .label(10),
            .returnUnit,
        ])

        #expect(shapes(blocks) == [
            BlockShape(instructions: [0], successors: [2, 1]),
            BlockShape(instructions: [1], successors: [2]),
            BlockShape(instructions: [2, 3], successors: []),
        ])
    }

    @Test
    func loopBackEdgeAndTrailingJumpArePreserved() {
        let loopBlocks = CoroutineLoweringPass().buildControlFlowBlocks([
            .label(10),
            .nop,
            .jump(10),
            .nop,
            .returnUnit,
        ])
        #expect(shapes(loopBlocks) == [
            BlockShape(instructions: [0, 1, 2], successors: [0]),
            BlockShape(instructions: [3, 4], successors: []),
        ])

        let trailingBlocks = CoroutineLoweringPass().buildControlFlowBlocks([
            .jump(20),
            .label(20),
        ])
        #expect(shapes(trailingBlocks) == [
            BlockShape(instructions: [0], successors: [1]),
            BlockShape(instructions: [1], successors: []),
        ])
    }

    @Test
    func duplicateLabelsUseTheLastDefinitionLikeTheLegacyMap() {
        let blocks = CoroutineLoweringPass().buildControlFlowBlocks([
            .label(10),
            .jump(10),
            .label(10),
            .returnUnit,
        ])

        #expect(shapes(blocks) == [
            BlockShape(instructions: [0, 1], successors: [1]),
            BlockShape(instructions: [2, 3], successors: []),
        ])
    }


    @Test
    func leanPathExercisesInputConversionAndOutputValidation() throws {
        let blocks = try #require(CoroutineLoweringPass().leanControlFlowBlocks([
            .jumpIfEqual(lhs: expr(1), rhs: expr(2), target: 2),
            .nop,
            .label(2),
            .returnUnit,
        ]))
        #expect(shapes(blocks) == [
            BlockShape(instructions: [0], successors: [2, 1]),
            BlockShape(instructions: [1], successors: [2]),
            BlockShape(instructions: [2, 3], successors: []),
        ])
    }

    @Test
    func leanPathDistinguishesSignedLabelExtremes() throws {
        let blocks = try #require(CoroutineLoweringPass().leanControlFlowBlocks([
            .label(.min),
            .jumpIfNotNull(value: expr(1), target: .max),
            .jump(.min),
            .label(.max),
            .returnUnit,
        ]))
        #expect(shapes(blocks) == [
            BlockShape(instructions: [0, 1], successors: [2, 1]),
            BlockShape(instructions: [2], successors: [0]),
            BlockShape(instructions: [3, 4], successors: []),
        ])
    }

    @Test
    func leanPlannerRejectsTruncatedInputBeforeOutputAllocation() {
        #expect(LeanControlFlowBlockPlanner.plan([4, 0, 0]) == nil)
    }

    @Test
    func leanBridgeReturnsAssignmentsAndEdges() throws {
        let input: [UInt64] = [
            4,
            3, 10,
            0, 0,
            1, 10,
            4, 0,
        ]
        let output = try #require(LeanControlFlowBlockPlanner.plan(input))
        #expect(output == [3, 3, 0, 1, 2, 2, 0, 2, 0, 1, 1, 2])
        #expect(try #require(LeanControlFlowBlockPlanner.plan([0])) == [0, 0])
    }

    @Test("Generated scan resolves directly through the typed dispatch")
    func directGeneratedScan() {
        // single terminal instruction -> one block, no edges
        let result = LeanParser.runScan(ControlFlowBlocksInput(words: [1, 4, 0]))
        #expect(result != nil)
        #expect(result?.output.first == 1)
        let klib = LeanParser.runScan(KlibIrIndexInput(words: [16, UInt64.max, 3, 5]))
        #expect(klib != nil)
        #expect(klib?.output.first == 2)
    }
}
#endif
