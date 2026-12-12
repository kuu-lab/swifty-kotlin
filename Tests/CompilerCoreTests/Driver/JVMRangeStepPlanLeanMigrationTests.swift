#if canImport(Testing)
import Testing
@testable import CompilerCore

@Suite("JVM range step plan Lean migration")
struct JVMRangeStepPlanLeanMigrationTests {
    private func reference(_ name: String) -> JVMValueType {
        .reference("kotlin/ranges/\(name)", nullable: false)
    }

    private func plan(
        receiverType: JVMValueType?,
        isCharRangeExpr: Bool = false,
        isUnsignedRangeExpr: Bool = false,
        isRangeExpr: Bool = false,
        stepValueType: JVMValueType? = nil,
        literal: LeanJVMRangeStepPlanner.Literal = .other
    ) throws -> LeanJVMRangeStepPlanner.Plan {
        try #require(LeanJVMRangeStepPlanner.plan(
            receiverType: receiverType,
            isCharRangeExpr: isCharRangeExpr,
            isUnsignedRangeExpr: isUnsignedRangeExpr,
            isRangeExpr: isRangeExpr,
            stepValueType: stepValueType,
            literal: literal
        ), "Lean binding returned no range-step plan")
    }

    @Test("Typed receiver and range-expression hints select the progression overload")
    func progressionSelection() throws {
        #expect(try plan(
            receiverType: reference("IntRange"),
            isCharRangeExpr: true,
            literal: .int(2)
        ) == .init(progression: .int, argumentAction: .intLiteralAsInt))
        #expect(try plan(
            receiverType: reference("LongProgression"),
            isUnsignedRangeExpr: true,
            literal: .int(2)
        ) == .init(progression: .long, argumentAction: .intLiteralAsLong))
        #expect(try plan(
            receiverType: nil,
            isCharRangeExpr: true,
            isRangeExpr: true,
            literal: .int(2)
        ) == .init(progression: .char, argumentAction: .intLiteralAsInt))
        #expect(try plan(
            receiverType: .long,
            isRangeExpr: true,
            literal: .int(2)
        ) == .init(progression: .long, argumentAction: .intLiteralAsLong))
        #expect(try plan(
            receiverType: .int,
            isRangeExpr: true,
            stepValueType: .int,
            literal: .other
        ) == .init(progression: .int, argumentAction: .convert))
        #expect(LeanJVMRangeStepPlanner.plan(
            receiverType: nil,
            isUnsignedRangeExpr: true,
            isRangeExpr: true,
            literal: .other
        ) == nil)
        #expect(LeanJVMRangeStepPlanner.plan(
            receiverType: .int,
            literal: .other
        ) == nil)
    }

    @Test("Integer literal rules preserve signed range and step parameter types")
    func literalActions() throws {
        #expect(try plan(
            receiverType: reference("IntRange"),
            literal: .int(Int64(Int32.max))
        ).argumentAction == .intLiteralAsInt)
        #expect(try plan(
            receiverType: reference("IntProgression"),
            literal: .int(Int64(Int32.min))
        ).argumentAction == .intLiteralAsInt)
        #expect(try plan(
            receiverType: reference("IntRange"),
            literal: .int(Int64(Int32.max) + 1)
        ).argumentAction == .intLiteralOutOfRange)
        #expect(try plan(
            receiverType: reference("CharProgression"),
            literal: .long(2)
        ).argumentAction == .longLiteralRequiresLong)
        #expect(try plan(
            receiverType: reference("LongRange"),
            literal: .long(2)
        ).argumentAction == .longLiteralAsLong)
        #expect(try plan(
            receiverType: reference("LongRange"),
            literal: .int(Int64(Int32.max) + 1)
        ).argumentAction == .intLiteralAsLong)
        #expect(try plan(
            receiverType: reference("IntRange"),
            stepValueType: .int
        ).argumentAction == .convert)
        #expect(try plan(
            receiverType: reference("IntRange"),
            stepValueType: .long
        ).argumentAction == .valueRequiresInt)
        #expect(try plan(
            receiverType: reference("LongProgression"),
            stepValueType: .int
        ).argumentAction == .valueRequiresLong)
        #expect(try plan(
            receiverType: reference("LongProgression"),
            stepValueType: .long
        ).argumentAction == .convert)
    }
}
#endif
