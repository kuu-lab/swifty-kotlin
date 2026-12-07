#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct AtomicfuDelegateInferenceTests {

    @Test
    func mutablePropertyByAtomicNullInfersTypeArgument() throws {
        let ctx = try semaContext(from: """
            import kotlinx.atomicfu.atomic
            class C {
                private var items: List<String>? by atomic(null)
                fun read(): List<String>? = items
                fun write(v: List<String>?) { items = v }
            }
            """)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func atomicDelegateWithIncompatibleValueTypeFails() throws {
        let ctx = try semaContext(from: """
            import kotlinx.atomicfu.atomic
            class C {
                private var items: Int by atomic("x")
            }
            """, expecting: [.error(atLeast: true)])
        #expect(
            ctx.diagnostics.hasError,
            "atomic(\"x\") cannot back an Int-typed mutable delegate"
        )
    }
}
#endif
