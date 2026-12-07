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
    func leanPlannerMapsKeptInstructionsAndAppendedReturn() throws {
        #expect(try #require(LeanBlockNormalizationPlanner.plan(kinds: [])) == [0])
        #expect(try #require(LeanBlockNormalizationPlanner.plan(kinds: [0, 4, 1, 2])) == [2, 4])
        #expect(try #require(LeanBlockNormalizationPlanner.plan(kinds: [0, 4, 1])) == [2, 0])
        #expect(try #require(LeanBlockNormalizationPlanner.plan(kinds: [3])) == [1])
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

@Suite("Spill slot layout planner")
struct SpillSlotLayoutPlannerTests {
    @Test("Authoritative layout matches position indexing for a range of spill counts")
    func parityWithPositions() {
        for count in [0, 1, 2, 3, 5, 8, 13] {
            let lean = LeanSpillSlotLayoutPlanner.slots(count: count)
            let legacy = LeanSpillSlotLayoutPlanner.fallback(count: count)
            #expect(lean == legacy, "count \(count)")
        }
    }

    @Test("Slots cover every position exactly once")
    func coverageAndDistinctness() {
        let slots = LeanSpillSlotLayoutPlanner.slots(count: 7) ?? []
        #expect(slots.count == 7)
        #expect(Set(slots).count == 7)
        #expect(slots == (0..<7).map { Int64($0) })
    }
    @Test("Generated scan resolves variable-length output through the typed dispatch")
    func directGeneratedScan() {
        let result = LeanParser.runScan(SpillSlotLayoutInput(words: [3, 1, 2, 3]))
        #expect(result != nil)
        #expect(result?.valid == 1)
        #expect(result?.slots == [0, 1, 2])
        // malformed word count -> invalid
        let malformed = LeanParser.runScan(SpillSlotLayoutInput(words: [4, 1, 2]))
        #expect(malformed?.valid == 0)
    }

}

private extension LeanSpillSlotLayoutPlanner {
    static func fallback(count: Int) -> [Int64] {
        (0..<count).map { Int64($0) }
    }
}

@Suite("Null assert planner")
struct NullAssertPlannerTests {
    @Test("Lean decision matches legacy fallback for every input combination")
    func leanDecisionMatchesLegacyFallbackForEveryInputCombination() {
        for probeCannotBeNull in [false, true] {
            for hasMessage in [false, true] {
                for hasPrimitiveUnbox in [false, true] {
                    for hasValueClassUnbox in [false, true] {
                        let input = LeanNullAssertPlanner.Input(
                            probeCannotBeNull: probeCannotBeNull,
                            hasMessage: hasMessage,
                            hasPrimitiveUnbox: hasPrimitiveUnbox,
                            hasValueClassUnbox: hasValueClassUnbox
                        )
                        #expect(LeanNullAssertPlanner.decision(input) == LeanNullAssertPlanner.fallbackDecision(input))
                    }
                }
            }
        }
    }

    @Test("non-nullable operand skips the throwing probe")
    func nonNullableOperandSkipsProbe() {
        let input = LeanNullAssertPlanner.Input(
            probeCannotBeNull: true, hasMessage: true, hasPrimitiveUnbox: false, hasValueClassUnbox: false
        )
        #expect(LeanNullAssertPlanner.authoritativeDecision(input).probeRoute == .skipProbe)
    }

    @Test("nullable operand always routes through a throwing probe")
    func nullableOperandEmitsThrowingProbe() {
        for hasMessage in [false, true] {
            let input = LeanNullAssertPlanner.Input(
                probeCannotBeNull: false, hasMessage: hasMessage, hasPrimitiveUnbox: false, hasValueClassUnbox: false
            )
            let route = LeanNullAssertPlanner.authoritativeDecision(input).probeRoute
            #expect(route == .notnull || route == .notnullMsg)
            #expect((route == .notnullMsg) == hasMessage)
        }
    }

    @Test("primitive unbox wins over value class unbox and copy")
    func primitiveUnboxWins() {
        let input = LeanNullAssertPlanner.Input(
            probeCannotBeNull: false, hasMessage: false, hasPrimitiveUnbox: true, hasValueClassUnbox: true
        )
        #expect(LeanNullAssertPlanner.authoritativeDecision(input).resultRoute == .primitiveUnbox)
    }

    @Test("plain copy when no unbox applies")
    func plainCopyWithoutUnboxes() {
        let input = LeanNullAssertPlanner.Input(
            probeCannotBeNull: false, hasMessage: false, hasPrimitiveUnbox: false, hasValueClassUnbox: false
        )
        #expect(LeanNullAssertPlanner.authoritativeDecision(input).resultRoute == .copyOperand)
    }
    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = NullAssertPlanScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(NullAssertPlanScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = NullAssertPlanScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        #expect(scalar?.call(NullAssertPlanInput(probeCannotBeNull: 0, hasMessage: 1, hasPrimitiveUnbox: 0, hasValueClassUnbox: 0))?.probeRoute == 2)
    }

}

private extension LeanNullAssertPlanner {
    static func fallbackDecision(_ input: Input) -> Decision {
        let probe: ProbeRoute = input.probeCannotBeNull
            ? .skipProbe
            : (input.hasMessage ? .notnullMsg : .notnull)
        let result: ResultRoute = input.hasPrimitiveUnbox
            ? .primitiveUnbox
            : (input.hasValueClassUnbox ? .valueClassUnbox : .copyOperand)
        return Decision(probeRoute: probe, resultRoute: result)
    }
}

@Suite("Safe member call strategy planner")
struct SafeMemberCallPlannerTests {
    private typealias Strategy = LeanSafeMemberCallPlanner.Strategy

    private func fallback(
        isLateinitForm: Bool, isScopeFunction: Bool, hasNoArgs: Bool,
        isConstCallee: Bool, receiverNonNullable: Bool
    ) -> Strategy {
        if isLateinitForm { return .lateinitIsInitialized }
        if isScopeFunction { return .scopeFunction }
        if hasNoArgs && isConstCallee && receiverNonNullable { return .constFold }
        return .defaultDispatch
    }

    @Test("Authoritative strategy matches fallback on every input combination")
    func parityWithFallback() {
        for lateinit in [false, true] {
            for scope in [false, true] {
                for noArgs in [false, true] {
                    for constCallee in [false, true] {
                        for nonNull in [false, true] {
                            let lean = LeanSafeMemberCallPlanner.decide(
                                isLateinitForm: lateinit, isScopeFunction: scope,
                                hasNoArgs: noArgs, isConstCallee: constCallee,
                                receiverNonNullable: nonNull
                            )
                            let legacy = fallback(
                                isLateinitForm: lateinit, isScopeFunction: scope,
                                hasNoArgs: noArgs, isConstCallee: constCallee,
                                receiverNonNullable: nonNull
                            )
                            #expect(lean == legacy, "\(lateinit) \(scope) \(noArgs) \(constCallee) \(nonNull)")
                        }
                    }
                }
            }
        }
    }

    @Test("Priority order and constant fold preconditions")
    func structuralProperties() {
        #expect(LeanSafeMemberCallPlanner.decide(
            isLateinitForm: true, isScopeFunction: true, hasNoArgs: true,
            isConstCallee: true, receiverNonNullable: true
        ) == .lateinitIsInitialized)
        #expect(LeanSafeMemberCallPlanner.decide(
            isLateinitForm: false, isScopeFunction: true, hasNoArgs: true,
            isConstCallee: true, receiverNonNullable: true
        ) == .scopeFunction)
        #expect(LeanSafeMemberCallPlanner.decide(
            isLateinitForm: false, isScopeFunction: false, hasNoArgs: true,
            isConstCallee: true, receiverNonNullable: true
        ) == .constFold)
        #expect(LeanSafeMemberCallPlanner.decide(
            isLateinitForm: false, isScopeFunction: false, hasNoArgs: true,
            isConstCallee: true, receiverNonNullable: false
        ) == .defaultDispatch)
    }
    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = SafeMemberCallScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(SafeMemberCallScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = SafeMemberCallScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        let input = SafeMemberCallInput(lateinitForm: 1, scopeFunction: 0, noArgs: 0, constCallee: 0, receiverNonNullable: 0)
        #expect(scalar?.call(input)?.tag == 0)
        let fallbackInput = SafeMemberCallInput(lateinitForm: 0, scopeFunction: 0, noArgs: 0, constCallee: 0, receiverNonNullable: 0)
        #expect(scalar?.call(fallbackInput)?.tag == 3)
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
