import Testing

@Suite
struct CodegenBackendInstantNominalOverrideTests {
    @Test(arguments: [true, false])
    func preservesInstantValueSemantics(useArtifact: Bool) throws {
        let source = """
        @file:OptIn(kotlin.time.ExperimentalTime::class)
        import kotlin.time.Instant

        fun typed(a: Instant, b: Instant): String = "${a.equals(b)}|${a.hashCode()}|${a.toString()}"
        fun erased(a: Any, b: Any): String = "${a.equals(b)}|${a.hashCode()}|${a.toString()}"
        fun nullable(a: Instant?): String = "${a?.hashCode()}|${a?.toString()}|${a.toString()}"

        fun main() {
            val first = Instant.fromEpochMilliseconds(-1)
            val equal = Instant.fromEpochMilliseconds(-1)
            val different = Instant.fromEpochMilliseconds(2)
            println(typed(first, equal))
            println(erased(first, equal))
            println(typed(first, different))
            println(erased(first, different))
            println(nullable(first))
            println(nullable(null))
            println((first::toString)())
            println((first::hashCode)())
            println((first::equals)(equal))
        }
        """
        let expected = """
        true|-590607552|1969-12-31T23:59:59.999Z
        true|-590607552|1969-12-31T23:59:59.999Z
        false|-590607552|1969-12-31T23:59:59.999Z
        false|-590607552|1969-12-31T23:59:59.999Z
        -590607552|1969-12-31T23:59:59.999Z|1969-12-31T23:59:59.999Z
        null|null|null
        1969-12-31T23:59:59.999Z
        -590607552
        true

        """
        try assertKotlinOutput(
            source,
            moduleName: "InstantNominalOverrides",
            expected: expected,
            allowDefaultStdlibLibrary: useArtifact
        )
    }
}
