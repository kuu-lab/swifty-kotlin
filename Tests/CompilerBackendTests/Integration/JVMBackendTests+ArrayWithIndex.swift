#if canImport(Testing)
@testable import CompilerCore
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

    @Test
    func arrayWithIndexUsesUserDefinedExtension() throws {
        try withWorkspace { root in
            try runM11("""
            fun IntArray.withIndex(): List<IndexedValue<Int>> = listOf(IndexedValue(9, 90))

            fun main() {
                val values = intArrayOf(10, 20)
                for ((index, value) in values.withIndex()) println("$index:$value")
                val indexed = values.withIndex()
                for ((index, value) in indexed) println("$index:$value")
            }
            """, expected: "9:90\n9:90\n", mode: .jvmJar, root: root)
        }
    }
}
#endif
