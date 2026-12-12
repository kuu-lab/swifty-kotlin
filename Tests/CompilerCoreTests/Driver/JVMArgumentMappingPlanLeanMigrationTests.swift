import Testing
@testable import CompilerCore

@Suite("JVM argument mapping plan Lean migration")
struct JVMArgumentMappingPlanLeanMigrationTests {
    @Test("Explicit mapping, label fallback, and positional selection retain precedence")
    func mappingPrecedence() throws {
        let facts = [
            JVMArgumentMappingFacts(contextIndex: nil, parameterIndex: 2, labelParameterIndex: 1),
            JVMArgumentMappingFacts(contextIndex: nil, parameterIndex: nil, labelParameterIndex: 0),
            JVMArgumentMappingFacts(contextIndex: nil, parameterIndex: nil, labelParameterIndex: nil)
        ]
        #expect(try #require(LeanParser.jvmArgumentMappingPlan(
            contextParameterCount: 0,
            valueParameterCount: 4,
            varargIndex: nil,
            arguments: facts
        )) == [.value(2), .value(0), .value(3)])
    }

    @Test("Context mappings take priority without advancing value position")
    func contextPriorityDoesNotAdvanceValueCursor() throws {
        let facts = [
            JVMArgumentMappingFacts(contextIndex: 0, parameterIndex: 1, labelParameterIndex: 1),
            JVMArgumentMappingFacts(contextIndex: nil, parameterIndex: nil, labelParameterIndex: nil)
        ]
        #expect(try #require(LeanParser.jvmArgumentMappingPlan(
            contextParameterCount: 1,
            valueParameterCount: 2,
            varargIndex: nil,
            arguments: facts
        )) == [.context(0), .value(0)])
    }

    @Test("Vararg captures positional arguments after cursor reaches its slot")
    func varargSelectionAfterCursor() throws {
        let facts = [
            JVMArgumentMappingFacts(contextIndex: nil, parameterIndex: nil, labelParameterIndex: nil),
            JVMArgumentMappingFacts(contextIndex: nil, parameterIndex: nil, labelParameterIndex: nil),
            JVMArgumentMappingFacts(contextIndex: nil, parameterIndex: 3, labelParameterIndex: 0),
            JVMArgumentMappingFacts(contextIndex: nil, parameterIndex: nil, labelParameterIndex: nil)
        ]
        #expect(try #require(LeanParser.jvmArgumentMappingPlan(
            contextParameterCount: 0,
            valueParameterCount: 4,
            varargIndex: 1,
            arguments: facts
        )) == [.value(0), .vararg(1), .value(3), .vararg(1)])
    }

    @Test("Duplicate and out-of-range mappings produce diagnostics in source order")
    func invalidMappingsRemainInSourceOrder() throws {
        let facts = [
            JVMArgumentMappingFacts(contextIndex: 0, parameterIndex: 1, labelParameterIndex: nil),
            JVMArgumentMappingFacts(contextIndex: 0, parameterIndex: nil, labelParameterIndex: nil),
            JVMArgumentMappingFacts(contextIndex: 2, parameterIndex: nil, labelParameterIndex: nil),
            JVMArgumentMappingFacts(contextIndex: nil, parameterIndex: 2, labelParameterIndex: nil),
            JVMArgumentMappingFacts(contextIndex: nil, parameterIndex: 2, labelParameterIndex: nil),
            JVMArgumentMappingFacts(contextIndex: nil, parameterIndex: 4, labelParameterIndex: nil)
        ]
        #expect(try #require(LeanParser.jvmArgumentMappingPlan(
            contextParameterCount: 1,
            valueParameterCount: 3,
            varargIndex: nil,
            arguments: facts
        )) == [.context(0), .invalidContext, .invalidContext, .value(2), .invalidValue, .invalidValue])
    }
}
