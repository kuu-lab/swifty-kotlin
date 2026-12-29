#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: ["", "@OptIn(ExperimentalUnsignedTypes::class)", "@ExperimentalUnsignedTypes"])
    func arrayWithIndexHonorsUnsignedOptIn(annotation: String) throws {
        try withWorkspace { root in
            let result = try compile("""
            \(annotation)
            fun indexed(values: UIntArray): Iterable<IndexedValue<UInt>> = values.withIndex()
            """, root: root, mode: .jvmJar)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let optInDiagnostics = result.1.filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }
            if annotation.isEmpty {
                #expect(optInDiagnostics.contains {
                    $0.severity == .warning && $0.message.contains("kotlin.ExperimentalUnsignedTypes")
                })
            } else {
                #expect(optInDiagnostics.isEmpty)
            }
        }
    }

    @Test(arguments: ["MutableList", "MutableSet"])
    func namedCollectionPredicateRequiresDeclaredLabel(receiver: String) throws {
        try withWorkspace { root in
            let result = try compile(
                """
                fun reject(values: \(receiver)<Int>): Boolean =
                    values.retainAll(other = { it > 0 })
                """,
                root: root,
                mode: .jvmClass
            )
            #expect(result.0 != 0)
            #expect(result.1.contains { $0.severity == .error && $0.code.hasPrefix("KSWIFTK-SEMA") })
        }
    }

    @Test
    func listBinarySearchByEnforcesComparableAndCrossinlineContract() throws {
        let source = """
        class UnorderedKey(val value: Int)
        fun incompatible(xs: List<UnorderedKey>) = xs.binarySearchBy(UnorderedKey(1)) { it }
        fun illegalNonLocalReturn(xs: List<Int>): Int {
            xs.binarySearchBy(1) { return it }
            return -1
        }
        """
        try withWorkspace { root in
            let (status, diagnostics) = try compile(source, root: root, mode: .jvmClass)
            #expect(status != 0)
            #expect(Set(diagnostics.filter { $0.severity == .error }.map(\.code)) == [
                "KSWIFTK-SEMA-BOUND",
                "KSWIFTK-SEMA-0042",
            ])
        }
    }

    @Test
    func mutableMapPutIfAbsentRejectsReadOnlyMap() throws {
        try assertJVMDiagnostics(
            """
        fun main() {
            val values: Map<String, String> = mapOf("a" to "b")
            values.putIfAbsent("c", "d")
        }
        """,
            code: "KSWIFTK-SEMA-0024",
            severity: .error,
            forbidICE: true,
            mode: .jvmClass
        )
    }
}
#endif
