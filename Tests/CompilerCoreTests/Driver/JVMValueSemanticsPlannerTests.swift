@testable import CompilerCore
import Testing

@Suite struct JVMValueSemanticsPlannerTests {
    @Test func selectionUsesNonSyntheticNamesAndLeanOrder() throws {
        let syntheticOnly = [
            function("equals", synthetic: true),
            function("hashCode", synthetic: true),
            function("toString", synthetic: true),
        ]
        let all = LeanJVMValueSemanticsPlanner.plans(existing: syntheticOnly, fieldType: .int)
        #expect(all.map(\.method) == [.equals, .hashCode, .toString])
        #expect(all.map(\.order) == [0, 1, 2])

        let differentEqualsShape = function("equals", synthetic: false, parameters: [.int])
        let withoutEquals = LeanJVMValueSemanticsPlanner.plans(existing: [differentEqualsShape], fieldType: .int)
        #expect(withoutEquals.map(\.method) == [.hashCode, .toString])

        let customHashCode = function("hashCode", synthetic: false)
        let syntheticToString = function("toString", synthetic: true)
        let partial = LeanJVMValueSemanticsPlanner.plans(existing: [customHashCode, syntheticToString], fieldType: .int)
        #expect(partial.map(\.method) == [.equals, .toString])
    }

    @Test func generatedMemberMetadataComesFromLeanPlan() throws {
        let plans = LeanJVMValueSemanticsPlanner.plans(existing: [], fieldType: .int)
        let equals = try #require(plans.first { $0.method == .equals })
        #expect(equals.resultKind == .boolean)
        #expect(equals.hasAnyParameter)
        #expect(equals.parameterNamedOther)
        #expect(equals.kotlinParameterNullable)
        #expect(equals.isOperator)
        #expect(equals.nonSynthetic)
        #expect(equals.javaParameterMetadata)
        #expect(equals.access == 0x11)

        for method in [LeanJVMValueSemanticsPlanner.Method.hashCode, .toString] {
            let plan = try #require(plans.first { $0.method == method })
            #expect(!plan.hasAnyParameter)
            #expect(!plan.parameterNamedOther)
            #expect(!plan.isOperator)
            #expect(plan.nonSynthetic)
            #expect(!plan.javaParameterMetadata)
            #expect(plan.access == 0x11)
        }
        #expect(try #require(plans.first { $0.method == .hashCode }).resultKind == .int)
        #expect(try #require(plans.first { $0.method == .toString }).resultKind == .string)
    }

    @Test func equalityPolicySeparatesFloatingCompareFromDirectEquality() throws {
        let cases: [(JVMValueType, LeanJVMValueSemanticsPlanner.EqualityPolicy)] = [
            (.float, .floatCompare),
            (.double, .doubleCompare),
            (.int, .direct),
            (.string, .direct),
            (.reference("[I", nullable: false), .direct),
        ]
        for (type, expected) in cases {
            guard case let .equality(actual) = try policy(.equals, fieldType: type) else {
                Issue.record("Expected an equality policy for \(type).")
                continue
            }
            #expect(actual == expected)
        }
    }

    @Test func hashPolicyFollowsTheFieldCarrier() throws {
        let unsignedArray = JVMValueType.unsignedArray(.uint, nullable: true)
        let cases: [(JVMValueType, LeanJVMValueSemanticsPlanner.HashPolicy)] = [
            (.reference("[I", nullable: false), .primitiveArray),
            (.reference("[Ljava/lang/String;", nullable: false), .objectArray),
            (.reference("[[I", nullable: false), .objectArray),
            (unsignedArray, .primitiveArray),
            (.uint, .primitiveUnsigned),
            (.ulong, .primitiveUnsigned),
            (.ubyte, .primitiveUnsigned),
            (.ushort, .primitiveUnsigned),
            (.boolean, .primitiveSigned),
            (.int, .primitiveSigned),
            (.long, .primitiveSigned),
            (.float, .primitiveSigned),
            (.double, .primitiveSigned),
            (.byte, .primitiveSigned),
            (.short, .primitiveSigned),
            (.char, .primitiveSigned),
            (.string, .objects),
            (.reference("example/Box", nullable: false), .objects),
        ]
        for (type, expected) in cases {
            guard case let .hash(actual) = try policy(.hashCode, fieldType: type) else {
                Issue.record("Expected a hash policy for \(type).")
                continue
            }
            #expect(actual == expected)
        }
    }

    @Test func renderPolicyFollowsArraysUnsignedCarriersAndAppendOverloads() throws {
        let unsignedArray = JVMValueType.unsignedArray(.uint, nullable: true)
        let cases: [(JVMValueType, LeanJVMValueSemanticsPlanner.RenderPolicy)] = [
            (.reference("[I", nullable: false), .primitiveArray),
            (.reference("[Ljava/lang/String;", nullable: false), .objectArray),
            (.reference("[[I", nullable: false), .objectArray),
            (unsignedArray, .appendObject),
            (.byte, .appendInt),
            (.short, .appendInt),
            (.int, .appendInt),
            (.uint, .appendObject),
            (.ulong, .appendObject),
            (.ubyte, .appendObject),
            (.ushort, .appendObject),
            (.boolean, .appendBoolean),
            (.long, .appendLong),
            (.float, .appendFloat),
            (.double, .appendDouble),
            (.char, .appendChar),
            (.string, .appendString),
            (.reference("example/Box", nullable: false), .appendObject),
        ]
        for (type, expected) in cases {
            guard case let .render(actual) = try policy(.toString, fieldType: type) else {
                Issue.record("Expected a render policy for \(type).")
                continue
            }
            #expect(actual == expected)
        }
    }

    private func policy(
        _ method: LeanJVMValueSemanticsPlanner.Method, fieldType: JVMValueType
    ) throws -> LeanJVMValueSemanticsPlanner.Policy {
        let plans = LeanJVMValueSemanticsPlanner.plans(existing: [], fieldType: fieldType)
        return try #require(plans.first { $0.method == method }).policy
    }

    private func function(_ name: String, synthetic: Bool, parameters: [JVMValueType] = []) -> JVMFunction {
        var function = JVMFunction(
            reference: JVMFunctionReference(name: name, parameters: parameters, result: .unit),
            isPrivate: false,
            locals: [],
            parameterCount: parameters.count,
            instructions: [],
            parameterNames: [],
            isInternal: false
        )
        function.isSynthetic = synthetic
        return function
    }
}
