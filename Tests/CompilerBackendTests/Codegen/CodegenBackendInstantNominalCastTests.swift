import Testing

@Suite
struct CodegenBackendInstantNominalCastTests {
    @Test
    func opaqueInstantsSurviveErasedInvocationChecks() throws {
        let source = """
        @file:OptIn(kotlin.time.ExperimentalTime::class)
        import kotlin.time.Instant

        fun main() {
            val first = Instant.fromEpochMilliseconds(-1)
            val second = Instant.fromEpochMilliseconds(-1)
            val instant: Any = first
            val unrelated: Any = "not an instant"
            println(instant is Instant)
            println(unrelated is Instant)
            println((first::equals)(second))
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "OpaqueInstantNominalCast",
            expected: "true\nfalse\ntrue\n"
        )
    }
}
