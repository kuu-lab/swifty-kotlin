#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func iteratorCursorContractsUseRepositoryStdlib() throws {
        try repositoryStdlibRuntimeRegression(name: "iteratorForUsesCursor", mode: .jvmJar)
    }
}
#endif
