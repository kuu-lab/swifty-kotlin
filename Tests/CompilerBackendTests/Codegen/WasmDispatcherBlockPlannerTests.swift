import CompilerCore
import Testing

@Suite
struct WasmDispatcherBlockPlannerTests {
    private static let operand = KIRExprID(rawValue: 0)

    @Test
    func emptyBodyHasNoBlocks() throws {
        let plan = try LeanWasmDispatcherPlanner.plan([])
        #expect(plan.blocks.isEmpty)
        #expect(plan.blockByLabel.isEmpty)
    }

    @Test
    func duplicateLabelsStartBlocksAndBranchesUseTheFirstDefinition() throws {
        let plan = try LeanWasmDispatcherPlanner.plan([
            .jump(.min), .nop, .label(.min), .label(.max), .label(.min), .jump(.max),
        ])

        #expect(plan.blocks == [0..<1, 1..<2, 2..<3, 3..<4, 4..<6])
        #expect(plan.blockByLabel == [Int32.min: 2, Int32.max: 3])
    }

    @Test(arguments: [
        KIRInstruction.jump(0),
        .jumpIfEqual(lhs: operand, rhs: operand, target: 0),
        .jumpIfNotNull(value: operand, target: 0),
        .rethrow(value: operand),
        .returnUnit,
        .returnValue(operand),
        .nonLocalReturn(nil),
        .resumeNonLocalReturn(operand),
    ])
    func terminatorsCloseTheirBlock(_ terminator: KIRInstruction) throws {
        let plan = try LeanWasmDispatcherPlanner.plan([.nop, terminator, .nop, terminator])
        #expect(plan.blocks == [0..<2, 2..<4])
        #expect(plan.blockByLabel.isEmpty)
    }

    @Test
    func conditionalReturnStaysInsideTheBlock() throws {
        let plan = try LeanWasmDispatcherPlanner.plan([
            .returnIfEqual(lhs: Self.operand, rhs: Self.operand), .nop,
        ])
        #expect(plan.blocks == [0..<2])
    }

    @Test
    func denseLabelTableFitsTheBridgeOutput() throws {
        let labels = (0..<128).map(Int32.init)
        let plan = try LeanWasmDispatcherPlanner.plan(labels.map(KIRInstruction.label))
        #expect(plan.blocks == labels.indices.map { $0..<($0 + 1) })
        #expect(plan.blockByLabel == Dictionary(uniqueKeysWithValues: labels.enumerated().map { ($1, $0) }))
    }
}
