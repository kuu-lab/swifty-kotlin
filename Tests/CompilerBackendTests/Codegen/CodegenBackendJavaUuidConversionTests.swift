@testable import CompilerCore
import Testing

@Suite
struct CodegenBackendJavaUuidConversionTests {
    @Test
    func javaUuidToKotlinUuidPreservesBothHalvesAndNil() throws {
        try assertKotlinOutput(
            """
            @file:OptIn(kotlin.uuid.ExperimentalUuidApi::class)
            import java.util.UUID
            import kotlin.uuid.Uuid
            import kotlin.uuid.toKotlinUuid

            fun main() {
                val high = UUID(Long.MIN_VALUE, -1L).toKotlinUuid()
                val low = UUID(0x0102030405060708L, Long.MIN_VALUE).toKotlinUuid()
                val nil = UUID(0L, 0L).toKotlinUuid()
                println(high.toHexString())
                println(low.toHexString())
                println(nil == Uuid.NIL)
            }
            """,
            moduleName: "JavaUuidConversion",
            expected: "8000000000000000ffffffffffffffff\n01020304050607088000000000000000\ntrue\n"
        )
    }
}
