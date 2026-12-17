#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func companionWithoutBodyEmitsDefaultAndNamedSingletons() throws {
        try runRuntimeParity("""
        data class Schedule(val count: Int) {
            companion object
        }

        class Room {
            companion object Factory
            fun number(): Int = 42
        }

        fun Schedule.Companion.empty(): Schedule = Schedule(0)
        fun Room.Factory.create(): Room = Room()

        fun main() {
            println(Schedule.empty().count)
            println(Room.create().number())
        }
        """, expected: "0\n42\n", mode: .jvmJar)
        
    }
}
#endif
