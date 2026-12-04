#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct SamCallArgumentEligibilityTests {
    @Test
    func defaultAndVarargShapeUsesDeclaredPositions() {
        let type = TypeSystem().intType
        let signature = FunctionSignature(
            parameterTypes: [type, type, type], returnType: type,
            valueParameterHasDefaultValues: [false, false, true],
            valueParameterIsVararg: [false, true, false]
        )
        #expect(!LeanParser.acceptsCallArity(0, signature: signature))
        #expect(LeanParser.acceptsCallArity(1, signature: signature))
        #expect(LeanParser.acceptsCallArity(5, signature: signature))
        #expect(LeanParser.positionalParameterIndex(-1, signature: signature) == nil)
        #expect(LeanParser.positionalParameterIndex(2, signature: signature) == 2)
        #expect(LeanParser.positionalParameterIndex(4, signature: signature) == 1)

        let fixed = FunctionSignature(
            parameterTypes: [type, type], returnType: type,
            valueParameterHasDefaultValues: [false, true]
        )
        #expect(!LeanParser.acceptsCallArity(0, signature: fixed))
        #expect(LeanParser.acceptsCallArity(1, signature: fixed))
        #expect(!LeanParser.acceptsCallArity(3, signature: fixed))
        #expect(LeanParser.positionalParameterIndex(2, signature: fixed) == nil)
    }

    @Test
    func narrowingIsStableAndRetainsTheOriginalPoolOnFailure() {
        #expect(LeanParser.narrowedSamCandidateIndices(
            argumentMatches: [1, 1, 1, 0, 1, 1], candidateCount: 3, checkedArgumentCount: 2
        ) == [0, 2])
        #expect(LeanParser.narrowedSamCandidateIndices(
            argumentMatches: [1, 0, 0, 1], candidateCount: 2, checkedArgumentCount: 2
        ) == [0, 1])
    }

    @Test
    func selectsSamOverloadUsingTheOverflowVarargElementType() throws {
        _ = try semaContext(from: """
        fun interface IntAction { fun run(value: Int): Int }
        fun interface TextAction { fun run(value: String): String }

        fun choose(action: TextAction, vararg values: String): String = action.run("")
        fun choose(action: IntAction, vararg values: Int): Int = action.run(1)

        fun intResult(): Int = choose({ it }, 1, 2)
        fun textResult(): String = choose({ it }, "a", "b")
        """, includeStdlib: false)
    }

    @Test
    func incompatibleSiblingsKeepTheOrdinaryOverloadDiagnostic() throws {
        _ = try semaContext(from: """
        fun interface Action { fun run(): Int }

        fun choose(value: String, action: Action): Int = action.run()
        fun choose(value: Int, action: Action): Int = action.run()
        fun call(): Int = choose(true) { 1 }
        """, expecting: [.error("KSWIFTK-SEMA-0473", containing: "Argument type mismatch.")],
             includeStdlib: false)
    }

    @Test
    func soleCandidateKeepsContextForOtherArguments() throws {
        _ = try semaContext(from: """
        fun interface Action { fun run(): Int }

        fun choose(value: Byte, action: Action): Int = action.run()
        fun call(): Int = choose(42) { 1 }
        """, includeStdlib: false)
    }
}
#endif
