#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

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

    // Cached-stdlib output is covered by case_string_to_list_receivers in strings_native.kt.
    @Test
    func testCharCollectionsFromBundledStdlibPreserveTextRepresentation() throws {
        try assertKotlinOutput(
            source,
            moduleName: "KUU603CharCollectionsSource",
            expected: expectedOutput,
            allowDefaultStdlibLibrary: false
        )
    }
}

#endif
