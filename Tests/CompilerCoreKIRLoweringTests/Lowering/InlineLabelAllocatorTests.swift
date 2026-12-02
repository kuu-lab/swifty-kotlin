#if canImport(Testing)
@testable import CompilerCore
import Testing

struct InlineLabelAllocatorTests {
    private func labelIDs(of instructions: [KIRInstruction]) -> [Int32] {
        instructions.flatMap { KIRLabelRelocation.labelIDs(of: $0) }
    }

    @Test
    func testCallerLabelsStartAboveEveryLabelTheCallerAlreadyReferences() {
        // The highest ID sits on a jump whose label is never defined in this
        // slice, so scanning only `.label` would hand it out again.
        var allocator = InlineLabelAllocator(callerBody: [
            .label(10000),
            .jump(10007),
            .returnUnit,
        ])
        #expect(allocator.allocateCallerLabel() == 10008)
        #expect(allocator.allocateCallerLabel() == 10009)
    }

    @Test
    func testCallerLabelsStartAtZeroForABodyWithoutLabels() {
        var allocator = InlineLabelAllocator(callerBody: [KIRInstruction.returnUnit])
        #expect(allocator.allocateCallerLabel() == 0)
    }

    @Test
    func testScratchLabelsStayAboveTheFloorAndTheCallersLabels() {
        var lowLabels = InlineLabelAllocator(callerBody: [KIRInstruction.label(10)])
        #expect(lowLabels.allocateScratchLabel() == 9000)

        var highLabels = InlineLabelAllocator(callerBody: [KIRInstruction.label(12000)])
        #expect(highLabels.allocateScratchLabel() == 12001)
    }

    @Test
    func testRelocateRewritesDefinitionsAndAllThreeJumpKinds() {
        let arena = KIRArena()
        let types = TypeSystem()
        let lhs = arena.appendExpr(.intLiteral(1), type: types.intType)
        let rhs = arena.appendExpr(.intLiteral(2), type: types.intType)
        let value = arena.appendTemporary(type: types.intType)

        var allocator = InlineLabelAllocator(callerBody: [KIRInstruction.label(10000)])
        let relocated = allocator.relocate([
            .jumpIfEqual(lhs: lhs, rhs: rhs, target: 9001),
            .jumpIfNotNull(value: value, target: 9002),
            .label(9000),
            .jump(9002),
            .label(9001),
            .label(9002),
        ])

        // Sorted source IDs 9000/9001/9002 take consecutive caller IDs, so the
        // stream's branching structure is unchanged.
        #expect(relocated == [
            .jumpIfEqual(lhs: lhs, rhs: rhs, target: 10002),
            .jumpIfNotNull(value: value, target: 10003),
            .label(10001),
            .jump(10003),
            .label(10002),
            .label(10003),
        ])
        #expect(allocator.allocateCallerLabel() == 10004)
    }

    @Test
    func testRelocateLeavesLabelFreeInstructionsAndEmptyStreamsAlone() {
        var allocator = InlineLabelAllocator(callerBody: [KIRInstruction.label(10000)])
        let instructions: [KIRInstruction] = [.nop, .returnUnit]
        #expect(allocator.relocate(instructions) == instructions)
        #expect(allocator.relocate([]) == [])
        // Neither call may consume an ID.
        #expect(allocator.allocateCallerLabel() == 10001)
    }

    @Test
    func testRelocateSharesTargetsAcrossLoopMarkersAndNonLocalReturnScopes() {
        var allocator = InlineLabelAllocator(callerBody: [KIRInstruction.label(10000)])
        var mapping: [Int32: Int32] = [:]
        let value = KIRExprID(rawValue: 0)
        let relocated = allocator.relocate([
            .jump(KIRExternalLoopJump.marker(for: 9002)),
            .beginNonLocalReturnScope(value: value, target: 9002),
            .jump(9002),
            .jump(KIRExternalLoopJump.marker(for: 8999)),
            .label(9002),
            .label(Int32.min),
        ], labelMapping: &mapping)

        #expect(mapping == [Int32.min: 10001, 9002: 10002])
        #expect(relocated == [
            .jump(KIRExternalLoopJump.marker(for: 10002)),
            .beginNonLocalReturnScope(value: value, target: 10002),
            .jump(10002),
            .jump(KIRExternalLoopJump.marker(for: 8999)),
            .label(10002),
            .label(10001),
        ])
    }

    @Test
    func testRelocateAtEndOfCallerLabelRange() {
        var allocator = InlineLabelAllocator(callerBody: [KIRInstruction.label(Int32.max - 2)])
        var mapping: [Int32: Int32] = [:]
        let instructions: [KIRInstruction] = [.jump(9000), .label(9000)]
        #expect(allocator.relocate(instructions, labelMapping: &mapping) == [
            .jump(Int32.max - 1), .label(Int32.max - 1),
        ])
        #expect(mapping == [9000: Int32.max - 1])
        #expect(!allocator.hasOverflowed)

        #expect(allocator.relocate(instructions, labelMapping: &mapping) == instructions)
        #expect(mapping.isEmpty)
        #expect(allocator.hasOverflowed)
    }

    @Test
    func testRelocatedExpansionsNeverShareALabelWithEachOtherOrTheCaller() throws {
        let callerBody: [KIRInstruction] = [.label(10000), .jump(10001), .label(10001)]
        var allocator = InlineLabelAllocator(callerBody: callerBody)

        // Two expansions built from the same callee body, plus the exit label
        // a non-local return needs between them.
        let calleeBody: [KIRInstruction] = [.jump(9000), .label(9000)]
        let firstRelocation = allocator.relocate(calleeBody)
        let first = try #require(firstRelocation)
        let exitLabel = allocator.allocateCallerLabel()
        let secondRelocation = allocator.relocate(calleeBody)
        let second = try #require(secondRelocation)

        let all = labelIDs(of: callerBody) + labelIDs(of: first) + [exitLabel] + labelIDs(of: second)
        let defined = (callerBody + first + second).compactMap { instruction -> Int32? in
            guard case let .label(id) = instruction else { return nil }
            return id
        } + [exitLabel]
        #expect(Set(defined).count == defined.count)
        #expect(Set(all).isSubset(of: Set(defined)))
    }

    @Test
    func testInitialisationWithInt32MaxDefinedLabelDetectsOverflowWithoutTrapping() {
        var allocator = InlineLabelAllocator(callerBody: [KIRInstruction.label(Int32.max)])
        #expect(allocator.hasOverflowed)
        #expect(allocator.allocateScratchLabel() == Int32.max)
        #expect(allocator.allocateCallerLabel() == Int32.max)
    }

    @Test
    func testInitialisationWithInt32MaxReferencedLabelDetectsOverflowWithoutTrapping() {
        var allocator = InlineLabelAllocator(callerBody: [KIRInstruction.jump(Int32.max)])
        #expect(allocator.hasOverflowed)
        #expect(allocator.allocateScratchLabel() == Int32.max)
        #expect(allocator.allocateCallerLabel() == Int32.max)
    }

    @Test
    func testInitialisationWithMaxSupportedLabelSucceedsWithoutOverflow() {
        var allocator = InlineLabelAllocator(callerBody: [
            .label(InlineLabelAllocator.maxSupportedLabel),
            .jump(InlineLabelAllocator.maxSupportedLabel),
        ])
        #expect(!allocator.hasOverflowed)
        #expect(allocator.allocateScratchLabel() == InlineLabelAllocator.maxSupportedLabel + 1)
        #expect(allocator.allocateCallerLabel() == InlineLabelAllocator.maxSupportedLabel + 1)
        #expect(!allocator.hasOverflowed)
    }
}
#endif
