#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension JVMBackendTests {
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
}
#endif
