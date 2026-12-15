#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func kuu4286LowPriorityCtorShimCompilesAndRuns(mode: EmitMode) throws {
        let source = """
        import kotlin.internal.LowPriorityInOverloadResolution

        class LocalDate(val year: Int, val month: Int, val day: Int)

        @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
        @LowPriorityInOverloadResolution
        @Deprecated("shim", ReplaceWith("LocalDate(year, month, day)"), level = DeprecationLevel.WARNING)
        fun LocalDate(year: Int, monthNumber: Int, dayOfMonth: Int): LocalDate =
            LocalDate(year = year, month = monthNumber, day = dayOfMonth)

        fun main() {
            println(LocalDate(2024, 1, 15).year)
            println(LocalDate(year = 2022, monthNumber = 6, dayOfMonth = 15).year)
        }
        """
        try assertJVMOutput(source, expected: "2024\n2022\n", mode: mode)
    }
}
#endif
