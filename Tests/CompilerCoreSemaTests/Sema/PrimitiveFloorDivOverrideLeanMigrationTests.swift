#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct PrimitiveFloorDivOverrideLeanMigrationTests {

    @Test
    func minimalSemaUserExtensionWinsAndPrimitiveFallbackRemains() throws {
        _ = try semaContext(from: """
        fun Long.floorDiv(value: Int): String = "user"

        fun probe() {
            val user: String = 7L.floorDiv(3)
            val fallback: Long = 7L.floorDiv(3L)
        }
        """, includeStdlib: false)
    }
}
#endif
