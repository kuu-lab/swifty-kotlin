#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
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
}
#endif
