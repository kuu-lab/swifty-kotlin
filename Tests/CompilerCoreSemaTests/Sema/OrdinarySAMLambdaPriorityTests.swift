@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct OrdinarySAMLambdaPriorityTests {
    @Test
    func directFunctionOverloadWinsOverSamAdaptation() throws {
        _ = try semaContext(from: """
        fun interface Action { fun call(value: Int): Int }
        fun pick(body: Action): String = "sam"
        fun pick(body: (Int) -> Int): Int = body(1)
        fun check(): Int = pick { it + 1 }
        """, includeStdlib: false)
    }

    @Test
    func directExtensionOverloadWinsOverSamAdaptation() throws {
        _ = try semaContext(from: """
        fun interface Action { fun call(value: Int): Int }
        class Receiver
        fun Receiver.pick(body: Action): String = "sam"
        fun Receiver.pick(body: (Int) -> Int): Int = body(1)
        fun Receiver.checkImplicit(): Int = pick { it + 1 }
        fun checkExplicit(receiver: Receiver): Int = receiver.pick { it + 1 }
        """, includeStdlib: false)
    }
}

extension OrdinarySAMLambdaPriorityTests {
    @Test
    func applicableMemberWithSamWinsOverDirectExtension() throws {
        _ = try semaContext(from: """
        fun interface Action { fun call(value: Int): Int }
        class Receiver {
            fun pick(body: Action): String = "member"
            fun checkImplicit(): String = pick { it + 1 }
        }
        fun Receiver.pick(body: (Int) -> Int): Int = body(1)
        fun checkExplicit(receiver: Receiver): String = receiver.pick { it + 1 }
        """, includeStdlib: false)
    }
}
