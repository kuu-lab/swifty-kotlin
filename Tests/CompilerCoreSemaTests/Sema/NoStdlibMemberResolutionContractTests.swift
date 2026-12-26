@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NoStdlibMemberResolutionContractTests {
    @Test(arguments: [
        "fun probe(values: List<Int>) = values.reversed()",
        "fun probe(values: Iterable<Int>) = values.asIterable()",
        "fun probe(values: Sequence<Int>) = values.toMutableSet()",
        "fun probe(values: List<Int>) = values.toIntArray()",
        "fun probe(values: List<Int>) = values.getOrNull(0)",
        "fun probe(values: MutableList<Int>) { values.sort() }",
        "fun probe(values: Sequence<Int>) = values.map { it }",
        "package kotlin.collections\ninterface Map<K, out V>\nfun probe(values: Map<Int, String>) = values.contains(1)",
        "fun probe(values: Array<Int>) = values.copyOf()",
        "fun probe(text: String) = text.chunked(2)",
        "fun probe(ch: Char) = ch.digitToInt()",
        "fun probe() = (2..2).random()",
    ])
    func migratedStdlibExtensionsRequireDeclarationsWithoutStdlib(snippet: String) throws {
        _ = try semaContext(
            from: snippet,
            expecting: [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: false
        )
    }

    @Test(arguments: [
        """
        fun probe(values: List<String>): String {
            fun List<String>.reversed(): String = "local"
            return values.reversed()
        }
        """,
        """
        private fun Sequence<Int>.toMutableSet(): String = "local"
        fun probe(values: Sequence<Int>?): String? = values?.toMutableSet()
        """,
        """
        fun probe(values: Array<String>): String {
            fun Array<String>.asIterable(): String = "local"
            return values.asIterable()
        }
        """,
        """
        package kotlin.collections
        interface Map<K, out V>
        fun probe(values: Map<String, Int>): String {
            fun Map<String, Int>.contains(key: String): String = "local"
            return values.contains("k")
        }
        """,
        """
        fun String.chunked(value: Boolean): Int = if (value) 1 else 0
        fun probe(text: String): Int = text.chunked(true)
        """,
    ])
    func lexicalSameNamedExtensionResolvesWithoutStdlib(snippet: String) throws {
        _ = try semaContext(from: snippet, includeStdlib: false)
    }
}
