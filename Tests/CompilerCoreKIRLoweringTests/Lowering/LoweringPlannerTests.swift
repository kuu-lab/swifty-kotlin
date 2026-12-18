@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct BlockNormalizationPlannerTests {
    private func makeModule(
        body: [KIRInstruction], locations: [SourceRange?], interner: StringInterner, arena: KIRArena
    ) -> (KIRModule, KIRDeclID) {
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 1), name: interner.intern("main"), params: [],
            returnType: TypeSystem().unitType, body: body, isSuspend: false, isInline: false,
            instructionLocations: locations
        )
        let declID = arena.appendDecl(.function(function))
        return (KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena), declID)
    }

    private func functionInDecl(_ declID: KIRDeclID, module: KIRModule) -> KIRFunction? {
        module.arena.decl(declID)?.function
    }

    private func range(_ offset: Int) -> SourceRange {
        SourceRange(
            start: SourceLocation(file: FileID(rawValue: 0), offset: offset),
            end: SourceLocation(file: FileID(rawValue: 0), offset: offset + 1)
        )
    }

    @Test
    func emptyFunctionReceivesReturnUnit() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (module, declID) = makeModule(body: [], locations: [], interner: interner, arena: arena)

        try NormalizeBlocksPass().run(module: module, ctx: makeKIRContext(interner: interner))

        let function = try #require(functionInDecl(declID, module: module))
        #expect(function.body == [.returnUnit])
        #expect(function.instructionLocations == [nil])
    }

    @Test
    func keptInstructionsKeepParallelSourceLocations() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let locations: [SourceRange?] = [range(10), range(20), range(30), range(40)]
        let (module, declID) = makeModule(
            body: [.beginBlock, .nop, .endBlock, .returnUnit],
            locations: locations, interner: interner, arena: arena
        )

        try NormalizeBlocksPass().run(module: module, ctx: makeKIRContext(interner: interner))

        let function = try #require(functionInDecl(declID, module: module))
        #expect(function.body == [.nop, .returnUnit])
        #expect(function.instructionLocations == [locations[1], locations[3]])
    }

    @Test
    func missingLocationsAndAlreadyReturningBodiesRemainAlignedAndIdempotent() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let value = arena.appendExpr(.temporary(0))
        let (module, declID) = makeModule(
            body: [.beginBlock, .nop, .endBlock, .returnValue(value)],
            locations: [], interner: interner, arena: arena
        )
        let ctx = makeKIRContext(interner: interner)

        try NormalizeBlocksPass().run(module: module, ctx: ctx)
        let once = try #require(functionInDecl(declID, module: module))
        #expect(once.body == [.nop, .returnValue(value)])
        #expect(once.instructionLocations == [nil, nil])

        try NormalizeBlocksPass().run(module: module, ctx: ctx)
        let twice = try #require(functionInDecl(declID, module: module))
        #expect(twice.body == once.body)
        #expect(twice.instructionLocations == once.instructionLocations)
    }
}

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

}

struct KIRStageTests {
    @Test
    func testDefaultLoweringPassesDeclareAnOrderedStagePipeline() {
        var stage: KIRStage = .raw

        for pass in LoweringPhase.makeDefaultPasses() {
            let passType = type(of: pass)
            #expect(
                passType.requiredStage == stage,
                "\(passType.name) requires \(passType.requiredStage), current stage is \(stage)"
            )
            #expect(
                passType.producedStage >= passType.requiredStage,
                "\(passType.name) regresses from \(passType.requiredStage) to \(passType.producedStage)"
            )
            stage = passType.producedStage
        }

        #expect(stage == .abiLowered)
    }

    @Test
    func testLoweringPhasePublishesABILoweredStageAfterSuccessfulRun() throws {
        let module = KIRModule(files: [], arena: KIRArena())
        let ctx = makeCompilationContext(
            inputs: [],
            moduleName: "KIRStage",
            includeStdlib: false
        )
        ctx.kir = module

        try LoweringPhase().run(ctx)

        #expect(module.stage == .abiLowered)
    }

    #if DEBUG
    @Test
    func testLoweringPhaseRejectsAnOutOfOrderPassBeforeRunningIt() {
        let module = KIRModule(files: [], arena: KIRArena())
        let ctx = makeCompilationContext(
            inputs: [],
            moduleName: "KIRStageViolation",
            includeStdlib: false
        )
        ctx.kir = module

        let incorrectlyOrderedPhase = LoweringPhase(passes: [
            TailrecLoweringPass(),
            NormalizeBlocksPass(),
            TailrecLoweringPass(),
        ])

        #expect(throws: KIRStageViolation.self) {
            try incorrectlyOrderedPhase.run(ctx)
        }
        #expect(module.stage == .desugared)
        #expect(module.executedLowerings == [
            TailrecLoweringPass.name,
            NormalizeBlocksPass.name,
        ])
    }
    #endif
}
