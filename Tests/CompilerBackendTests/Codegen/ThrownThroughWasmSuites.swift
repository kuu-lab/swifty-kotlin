@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

struct ThrownChannelPlannerTests {
    private typealias Plan = LeanThrownChannelPlanner.Plan

    @Test
    func routesEachPlanCode() {
        let table: [(hasSlot: Bool, hasResult: Bool, hasCopyTarget: Bool, expected: Plan?)] = [
            (false, true, true, nil),
            (true, false, false, .branchOnNonzero),
            (true, true, false, .storeResult),
            (true, true, true, .storeCopyTarget),
        ]
        for row in table {
            let actual = LeanThrownChannelPlanner.plan(
                hasSlot: row.hasSlot,
                hasResult: row.hasResult,
                hasCopyTarget: row.hasCopyTarget
            )
            #expect(actual == row.expected, "\(row)")
        }
    }
}

@Suite("Verification type planner")
struct VerificationTypePlannerTests {
    @Test("uninitialized slots never encode as their type tag")
    func uninitializedSafety() {
        for stackKind in 0 ... 4 {
            let tag = LeanVerificationTypePlanner.authoritativeTag(isHandlerSlot: false, uninitialized: 7, isThis: false, stackKind: stackKind)
            #expect("\(tag)" == "uninitializedAt(7)")
            let thisTag = LeanVerificationTypePlanner.authoritativeTag(isHandlerSlot: false, uninitialized: -1, isThis: true, stackKind: stackKind)
            #expect("\(thisTag)" == "uninitializedThis")
        }
    }

    @Test("handler slots always encode as top")
    func handlerIsTop() {
        let tag = LeanVerificationTypePlanner.authoritativeTag(isHandlerSlot: true, uninitialized: nil, isThis: false, stackKind: 0)
        #expect("\(tag)" == "top")
    }
}

@Suite
struct VirtualCallPlannerTests {
    @Test(arguments: [
        (argumentCount: 1, appendThrownChannel: false),
        (argumentCount: 4, appendThrownChannel: true),
    ])
    func vtablePlanPreservesSlotAndPhysicalArguments(
        argumentCount: Int,
        appendThrownChannel: Bool
    ) throws {
        let plan = try #require(LeanVirtualCallPlanner.plan(
            argumentCount: argumentCount,
            dispatch: .vtable(slot: 7),
            appendThrownChannel: appendThrownChannel
        ))
        #expect(plan.dispatch == .vtable(slot: 7))
        #expect(plan.argumentPositions == Array(0 ..< argumentCount))
        #expect(plan.thrownChannelPosition == (appendThrownChannel ? argumentCount : nil))
    }

    @Test
    func interfacePlansPreserveBothSlots() throws {
        let staticPlan = try #require(LeanVirtualCallPlanner.plan(
            argumentCount: 2,
            dispatch: .itable(interfaceSlot: 4, methodSlot: 5),
            appendThrownChannel: true
        ))
        #expect(staticPlan.dispatch == .itable(interfaceSlot: 4, methodSlot: 5))
        #expect(staticPlan.argumentPositions == [0, 1])

        let dynamicPlan = try #require(LeanVirtualCallPlanner.plan(
            argumentCount: 3,
            dispatch: .itableDynamic(interfaceType: -9, methodSlot: 6),
            appendThrownChannel: false
        ))
        #expect(dynamicPlan.dispatch == .itableDynamic(interfaceType: -9, methodSlot: 6))
        #expect(dynamicPlan.argumentPositions == [0, 1, 2])
        #expect(dynamicPlan.thrownChannelPosition == nil)
    }
}

struct WasmLEB128Tests {
    private func requireLeanEncoders() throws {
        try #require(LeanLEB128Encoder.unsigned(0) != nil, "Unsigned Wasm LEB128 requires Lean. Rebuild it with Scripts/build_lean.sh.")
        try #require(LeanLEB128Encoder.signed(0) != nil, "Signed Wasm LEB128 requires Lean. Rebuild it with Scripts/build_lean.sh.")
    }

    @Test
    func wasmCodeUsesCommonEncoderForInstructionImmediates() throws {
        try requireLeanEncoders()

        var call = WasmCode()
        call.call(16_384)
        #expect(call.bytes == [WasmOpcode.call, 128, 128, 1])

        var constant = WasmCode()
        constant.i64Const(Int64.min)
        #expect(constant.bytes == [WasmOpcode.i64Const, 128, 128, 128, 128, 128, 128, 128, 128, 128, 127])
    }
}
