#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func publicInlineFacadeReferenceInvokesWithoutReflectiveAccess() throws {
        let source = """
        fun reference(values: Sequence<Int>): ((Int) -> Int) -> Grouping<Int, Int> =
            values::groupingBy

        fun main() {
            val ref = reference(sequenceOf(1, 2, 3))
            val grouping = ref { it % 2 }
            println(grouping.keyOf(3))
        }
        """
        try withWorkspace { root in
            let compiled = try compile(source, root: root, mode: .jvmClass)
            try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")
            let runtime = try m11Runtime()
            let classes = root.appendingPathComponent("classes").path
            let generated = try java(["-cp", classes + ":" + runtime, "HelloKt"])
            #expect(generated.exitCode == 0)
            #expect(generated.stdout == "1\n")
            #expect(generated.stderr.isEmpty)

            let reference = try jvmTool("kotlinc", ["hello.kt", "-cp", runtime, "-d", "reference.jar"], root: root)
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            let stock = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + runtime, "HelloKt"])
            #expect(stock.exitCode == 0)
            #expect(stock.stdout == generated.stdout)
            #expect(stock.stderr.isEmpty)
        }
    }
}
#endif
