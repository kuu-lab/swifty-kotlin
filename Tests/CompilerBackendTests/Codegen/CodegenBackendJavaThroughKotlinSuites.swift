#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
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

@Suite
struct CodegenBackendKUU603CharCollectionTests {
    private let source = """
    fun main() {
        println("hello".toList())
        println("hello".toList().toSet().sorted())
        println("hello".toList().associateWith { it.code })
        println("hello".groupBy { it }.mapValues { it.value.size })
        val source = mutableMapOf('h' to 1, 'i' to 2)
        val viaEntries = mutableMapOf<Char, Int>()
        for (entry in source.entries) {
            viaEntries[entry.key] = entry.value
        }
        println(viaEntries)
    }
    """

    private let expectedOutput = """
    [h, e, l, l, o]
    [e, h, l, o]
    {h=104, e=101, l=108, o=111}
    {h=1, e=1, l=2, o=1}
    {h=1, i=2}
    """ + "\n"

    @Test
    func testCharCollectionsFromBundledStdlibPreserveTextRepresentation() throws {
        try assertKotlinOutput(
            source,
            moduleName: "KUU603CharCollectionsSource",
            expected: expectedOutput,
            allowDefaultStdlibLibrary: false
        )
    }

    @Test
    func testCharCollectionsFromPrecompiledStdlibPreserveTextRepresentation() throws {
        try assertKotlinOutput(
            source,
            moduleName: "KUU603CharCollectionsArtifact",
            expected: expectedOutput,
            allowDefaultStdlibLibrary: true
        )
    }
}

@Suite
struct CodegenBackendKotlinVersionTests {

    @Test
    func testCodegenCompilesKotlinVersionComponents() throws {
        let source = """
        fun main() {
            val short = KotlinVersion(2, 1)
            val full = KotlinVersion(2, 1, 20)
            println(short.patch)
            println(full.major)
            println(full.minor)
            println(full.patch)
        }
        """

        try assertKotlinOutput(source, moduleName: "KotlinVersionComponents", expected: "0\n2\n1\n20\n")
    }

    @Test
    func testCodegenCompilesKotlinVersionComparisonHelpers() throws {
        let source = """
        fun main() {
            val baseline = KotlinVersion(2, 1, 20)
            println(KotlinVersion.CURRENT.isAtLeast(1, 0))
            println(baseline.compareTo(KotlinVersion(2, 1)) > 0)
            println(baseline < KotlinVersion(2, 2, 0))
            println(baseline.isAtLeast(2, 1, 21))
            println(KotlinVersion.CURRENT.toString())
        }
        """

        try assertKotlinOutput(source, moduleName: "KotlinVersionComparisonHelpers", expected: "true\ntrue\ntrue\nfalse\n2.4.20\n")
    }
}
#endif
