#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct NestedClassifierCompanionInvokeLeanMigrationTests {
    private let slotObjectSelf: UInt64 = 0
    private let slotCompanionBlock: UInt64 = 1
    private let slotCompanion: UInt64 = 2

    @Test
    func leanBridgeKeepsReceiverSlotPriorityOrder() throws {
        #expect(LeanParser.nestedClassifierCompanionInvokeSlots(
            objectSelfPresent: true,
            companionBlockPresent: true,
            companionPresent: true
        ) == [slotObjectSelf, slotCompanionBlock, slotCompanion])
        #expect(LeanParser.nestedClassifierCompanionInvokeSlots(
            objectSelfPresent: false,
            companionBlockPresent: true,
            companionPresent: true
        ) == [slotCompanionBlock, slotCompanion])
        #expect(LeanParser.nestedClassifierCompanionInvokeSlots(
            objectSelfPresent: true,
            companionBlockPresent: false,
            companionPresent: false
        ) == [slotObjectSelf])
        #expect(LeanParser.nestedClassifierCompanionInvokeSlots(
            objectSelfPresent: false,
            companionBlockPresent: false,
            companionPresent: false
        ) == [])
    }

    @Test
    func leanBridgeSelectsOnlyOperatorInvokeCandidatesInLookupOrder() throws {
        #expect(LeanParser.nestedClassifierCompanionInvokeOperatorIndices(
            isOperator: [false, true, false, true, true]
        ) == [1, 3, 4])
        #expect(LeanParser.nestedClassifierCompanionInvokeOperatorIndices(
            isOperator: [false, false]
        ) == [])
    }

    @Test
    func leanBridgePlansVisibleInvisibleAndDroppedCandidates() throws {
        let visible = try #require(LeanParser.nestedClassifierCompanionInvokeVisibilityPlan(statuses: [
            LeanParser.nestedClassifierCompanionInvokeStatusInvisible,
            LeanParser.nestedClassifierCompanionInvokeStatusVisible,
            LeanParser.nestedClassifierCompanionInvokeStatusInvisible,
        ]))
        #expect(visible.action == LeanParser.nestedClassifierCompanionInvokeActionProceed)
        #expect(visible.firstInvisibleIndex == 0)
        #expect(visible.visibleIndices == [1])
        #expect(visible.invisibleIndices == [0, 2])

        let invisibleOnly = try #require(LeanParser.nestedClassifierCompanionInvokeVisibilityPlan(statuses: [
            LeanParser.nestedClassifierCompanionInvokeStatusDropped,
            LeanParser.nestedClassifierCompanionInvokeStatusInvisible,
            LeanParser.nestedClassifierCompanionInvokeStatusInvisible,
        ]))
        #expect(invisibleOnly.action == LeanParser.nestedClassifierCompanionInvokeActionVisibilityError)
        #expect(invisibleOnly.firstInvisibleIndex == 1)
        #expect(invisibleOnly.visibleIndices == [])
        #expect(invisibleOnly.invisibleIndices == [1, 2])

        let droppedOnly = try #require(LeanParser.nestedClassifierCompanionInvokeVisibilityPlan(statuses: [
            LeanParser.nestedClassifierCompanionInvokeStatusDropped,
            LeanParser.nestedClassifierCompanionInvokeStatusDropped,
        ]))
        #expect(droppedOnly.action == LeanParser.nestedClassifierCompanionInvokeActionEmptyAfterVisibility)
        #expect(droppedOnly.firstInvisibleIndex == 2)
        #expect(droppedOnly.visibleIndices == [])
        #expect(droppedOnly.invisibleIndices == [])
    }

    @Test
    func leanBridgeMatchesReferenceModelForEnumeratedInputs() throws {
        for mask in 0 ..< 8 {
            let objectSelf = mask & 1 != 0
            let companionBlock = mask & 2 != 0
            let companion = mask & 4 != 0
            var reference: [UInt64] = []
            if objectSelf { reference.append(slotObjectSelf) }
            if companionBlock { reference.append(slotCompanionBlock) }
            if companion { reference.append(slotCompanion) }
            #expect(LeanParser.nestedClassifierCompanionInvokeSlots(
                objectSelfPresent: objectSelf,
                companionBlockPresent: companionBlock,
                companionPresent: companion
            ) == reference)
        }

        for length in 0 ... 5 {
            let combinations = 1 << length
            for mask in 0 ..< combinations {
                let flags = (0 ..< length).map { index in mask & (1 << index) != 0 }
                let reference = flags.indices.compactMap { index in flags[index] ? UInt64(index) : nil }
                #expect(LeanParser.nestedClassifierCompanionInvokeOperatorIndices(isOperator: flags) == reference)
            }
        }

        for length in 0 ... 4 {
            let combinations = length == 0 ? 1 : Int(pow(3.0, Double(length)))
            for encoded in 0 ..< combinations {
                var remainder = encoded
                let statuses = (0 ..< length).map { _ -> UInt64 in
                    let status = UInt64(remainder % 3)
                    remainder /= 3
                    return status
                }
                let visible = statuses.indices.compactMap { index in
                    statuses[index] == LeanParser.nestedClassifierCompanionInvokeStatusVisible ? UInt64(index) : nil
                }
                let invisible = statuses.indices.compactMap { index in
                    statuses[index] == LeanParser.nestedClassifierCompanionInvokeStatusInvisible ? UInt64(index) : nil
                }
                let action = visible.isEmpty
                    ? (invisible.isEmpty
                        ? LeanParser.nestedClassifierCompanionInvokeActionEmptyAfterVisibility
                        : LeanParser.nestedClassifierCompanionInvokeActionVisibilityError)
                    : LeanParser.nestedClassifierCompanionInvokeActionProceed
                let reference = LeanNestedClassifierCompanionInvokeVisibilityPlan(
                    action: action,
                    firstInvisibleIndex: invisible.first ?? UInt64(statuses.count),
                    visibleIndices: visible,
                    invisibleIndices: invisible
                )
                #expect(LeanParser.nestedClassifierCompanionInvokeVisibilityPlan(statuses: statuses) == reference)
            }
        }
    }

    private func invokeOwnerNames(in source: String) throws -> [String] {
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let names = ast.arena.exprs.indices.compactMap { index -> String? in
            let id = ExprID(rawValue: Int32(index))
            guard sema.bindings.isInvokeOperatorCall(id),
                  let binding = sema.bindings.callBinding(for: id),
                  let ownerID = sema.symbols.parentSymbol(for: binding.chosenCallee),
                  let owner = sema.symbols.symbol(ownerID)
            else {
                return nil
            }
            return ctx.interner.resolve(owner.name)
        }
        return names
    }

    @Test
    func nestedObjectSelfInvokeIsSelected() throws {
        let names = try invokeOwnerNames(in: """
        interface Contract {
            object Entry { operator fun invoke(text: String): String = "obj:" + text }
        }
        fun value(): String = Contract.Entry("inner")
        """)
        #expect(names == ["Entry"])
    }

    @Test
    func companionBlockInvokeWinsBeforeSourceCompanionObject() throws {
        let names = try invokeOwnerNames(in: """
        interface Contract {
            class Entry {
                companion { operator fun invoke(text: String): String = "block:" + text }
                companion object { operator fun invoke(text: String): String = "object:" + text }
            }
        }
        fun value(): String = Contract.Entry("inner")
        """)
        #expect(names == ["$CompanionBlocks"])
    }

    @Test
    func nonOperatorCompanionBlockInvokeDoesNotStopCompanionObjectLookup() throws {
        let names = try invokeOwnerNames(in: """
        interface Contract {
            class Entry {
                companion { fun invoke(text: String): String = "block:" + text }
                companion object { operator fun invoke(text: String): String = "object:" + text }
            }
        }
        fun value(): String = Contract.Entry("inner")
        """)
        #expect(names == ["Companion"])
    }

    @Test
    func invisibleOnlyFirstOperatorSetStopsBeforeSourceCompanionObject() throws {
        let ctx = makeContextFromSource("""
        interface Contract {
            class Entry {
                companion { private operator fun invoke(text: String): String = "block:" + text }
                companion object { operator fun invoke(text: String): String = "object:" + text }
            }
        }
        fun value(): String = Contract.Entry("inner")
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0040"], "\(ctx.diagnostics.diagnostics)")
    }
}
#endif
