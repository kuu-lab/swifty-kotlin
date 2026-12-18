#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct CodegenBackendCollectionIsNullOrEmptyTests {
    @Test
    func testNullableCollectionsIsNullOrEmptyAtRuntime() throws {
        let source = """
        fun list(value: List<Int>?) = value.isNullOrEmpty()
        fun set(value: Set<Int>?) = value.isNullOrEmpty()
        fun map(value: Map<String, Int>?) = value.isNullOrEmpty()
        fun array(value: Array<Int>?) = value.isNullOrEmpty()
        fun collection(value: Collection<Int>?) = value.isNullOrEmpty()

        fun main() {
            println(list(null))
            println(list(emptyList()))
            println(list(listOf(1)))
            println(set(null))
            println(set(emptySet()))
            println(set(setOf(1)))
            println(map(null))
            println(map(emptyMap()))
            println(map(mapOf("entry" to 1)))
            println(array(null))
            println(array(emptyArray()))
            println(array(arrayOf(1)))
            println(collection(null))
            println(collection(emptySet()))
            println(collection(setOf(1)))
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "NullableCollectionsIsNullOrEmpty",
            expected: String(repeating: "true\ntrue\nfalse\n", count: 5)
        )
    }
}
#endif
