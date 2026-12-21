#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func m22MapFactoriesAndConversions() throws {
        let mode: EmitMode = .jvmClass
        let declarationsSource = #"""
        fun exerciseMapAPI(map: Map<String, Int>, comparator: kotlin.Comparator<String>) {
            val linked: java.util.LinkedHashMap<String, Int> = linkedMapOf()
            val linkedWithPairs: java.util.LinkedHashMap<String, Int> = linkedMapOf(Pair("b", 2), Pair("a", 1))
            val sorted: java.util.SortedMap<String, Int> = sortedMapOf()
            val sortedWithPairs: java.util.SortedMap<String, Int> = sortedMapOf(Pair("b", 2), Pair("a", 1))
            val sortedWithComparator: java.util.SortedMap<String, Int> = sortedMapOf(comparator)
            val sortedWithComparatorAndPairs: java.util.SortedMap<String, Int> = sortedMapOf(comparator, Pair("b", 2))
            val mutable: MutableMap<String, Int> = map.toMutableMap()
            val snapshot: Map<String, Int> = map.toMap()
            val sortedCopy: java.util.SortedMap<String, Int> = map.toSortedMap()
            val sortedCopyWithComparator: java.util.SortedMap<String, Int> = map.toSortedMap(comparator)
        }
        """#

        try withWorkspace { root in
            let declarations = try m22Build(
                root: root,
                sources: [("surface.kt", declarationsSource)],
                name: mode == .jvmJar ? "surface.jar" : "surface-classes",
                mode: .jvmClass
            )
            try #require(
                declarations.1 == 0,
                "Bundled declaration diagnostics: \(declarations.2.map { "\($0.code): \($0.message)" })"
            )

        }
    }
}
#endif
