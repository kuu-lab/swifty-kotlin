#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct SamCallArgumentEligibilityTests {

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
