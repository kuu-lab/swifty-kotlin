#if canImport(Testing)
import Testing

extension JVMBackendTests {
    @Test func memoryOrderCompatibilityEnumIsEmittedWithConsumer() throws {
        try withWorkspace { root in
            let source = """
            import kotlin.concurrent.atomics.MemoryOrder
            fun main() {
                println(MemoryOrder.RELAXED.ordinal)
                println(MemoryOrder.SEQUENTIALLY_CONSISTENT.ordinal)
                println(MemoryOrder.ACQUIRE_RELEASE.name)
            }
            """
            try assertJVMAppOutput(
                root: root, sources: [("Main.kt", source)],
                expected: "0\n4\nACQUIRE_RELEASE\n"
            )
        }
    }
}
#endif
