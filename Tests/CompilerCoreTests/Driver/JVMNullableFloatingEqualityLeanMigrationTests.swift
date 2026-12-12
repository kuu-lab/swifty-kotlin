import Testing
@testable import CompilerCore

@Suite("JVM nullable floating equality Lean migration")
struct JVMNullableFloatingEqualityLeanMigrationTests {
    private typealias Plan = LeanJVMNullableFloatingEquality.Plan

    private func object(_ nullable: Bool = true) -> JVMValueType {
        .reference("java/lang/Object", nullable: nullable)
    }

    private func leanPlan(op: BinaryOp, left: JVMValueType, right: JVMValueType) throws -> Plan {
        try #require(
            LeanJVMNullableFloatingEquality.plan(op: op, left: left, right: right),
            "Lean binding unavailable"
        )
    }

    @Test("Float and Double routes preserve equality polarity")
    func polarity() throws {
        let floatWrapper = JVMValueType.reference("java/lang/Float", nullable: true)
        let doubleWrapper = JVMValueType.reference("java/lang/Double", nullable: true)
        #expect(try leanPlan(op: .equal, left: floatWrapper, right: .float) == .nullableIEEE(primitive: .float, inverted: false))
        #expect(try leanPlan(op: .notEqual, left: floatWrapper, right: .float) == .nullableIEEE(primitive: .float, inverted: true))
        #expect(try leanPlan(op: .equal, left: .double, right: doubleWrapper) == .nullableIEEE(primitive: .double, inverted: false))
        #expect(try leanPlan(op: .notEqual, left: .double, right: doubleWrapper) == .nullableIEEE(primitive: .double, inverted: true))
    }

    @Test("Primitive-only, mixed-family and Any-widened comparisons fall back")
    func fallbackCases() throws {
        let floatWrapper = JVMValueType.reference("java/lang/Float", nullable: true)
        let doubleWrapper = JVMValueType.reference("java/lang/Double", nullable: true)
        #expect(try leanPlan(op: .equal, left: .float, right: .float) == .fallback)
        #expect(try leanPlan(op: .equal, left: .double, right: .double) == .fallback)
        #expect(try leanPlan(op: .equal, left: floatWrapper, right: .double) == .fallback)
        #expect(try leanPlan(op: .equal, left: doubleWrapper, right: .float) == .fallback)
        #expect(try leanPlan(op: .equal, left: object(), right: floatWrapper) == .fallback)
        #expect(try leanPlan(op: .equal, left: doubleWrapper, right: object()) == .fallback)
        #expect(try leanPlan(op: .lessThan, left: floatWrapper, right: floatWrapper) == .fallback)
    }
}
