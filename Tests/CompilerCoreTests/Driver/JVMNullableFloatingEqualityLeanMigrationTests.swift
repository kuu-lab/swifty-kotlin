import Testing
@testable import CompilerCore

@Suite("JVM nullable floating equality Lean migration")
struct JVMNullableFloatingEqualityLeanMigrationTests {
    private typealias Plan = LeanJVMNullableFloatingEquality.Plan

    private func object(_ nullable: Bool = true) -> JVMValueType {
        .reference("java/lang/Object", nullable: nullable)
    }

    private func legacyPlan(op: BinaryOp, left: JVMValueType, right: JVMValueType) -> Plan {
        guard op == .equal || op == .notEqual else { return .fallback }
        let floating: [(JVMValueType, String)] = [(.float, "java/lang/Float"), (.double, "java/lang/Double")]
        for (primitive, wrapper) in floating {
            if (left == primitive || left.referenceName == wrapper)
                && (right == primitive || right.referenceName == wrapper)
                && (left.referenceName != nil || right.referenceName != nil) {
                return .nullableIEEE(primitive: primitive, inverted: op == .notEqual)
            }
        }
        return .fallback
    }

    private func leanPlan(op: BinaryOp, left: JVMValueType, right: JVMValueType) throws -> Plan {
        try #require(
            LeanJVMNullableFloatingEquality.plan(op: op, left: left, right: right),
            "Lean binding unavailable"
        )
    }

    @Test("Lean decision matches the legacy selection matrix")
    func parityAcrossSelectionMatrix() throws {
        let floatWrapper = JVMValueType.reference("java/lang/Float", nullable: true)
        let doubleWrapper = JVMValueType.reference("java/lang/Double", nullable: true)
        let shapes: [JVMValueType] = [
            .float, .double, floatWrapper, doubleWrapper,
            .int, .boolean, .unit, .string, object(), object(false),
        ]
        for op in [BinaryOp.equal, .notEqual, .lessThan, .add] {
            for left in shapes {
                for right in shapes {
                    let actual = try leanPlan(op: op, left: left, right: right)
                    #expect(
                        actual == legacyPlan(op: op, left: left, right: right),
                        "op \(op) left \(left) right \(right)"
                    )
                }
            }
        }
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
