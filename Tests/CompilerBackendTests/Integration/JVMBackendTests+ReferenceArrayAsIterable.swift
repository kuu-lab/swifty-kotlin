#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func referenceArrayAsIterableUsesRepositoryStdlib() throws {
        try repositoryStdlibRuntimeRegression(name: "referenceArrayAsIterable", mode: .jvmJar)
    }

    @Test
    func referenceArrayAsIterableRunsOfficialKotlinConsumer() throws {
        try officialKotlinRuntimeRegression(name: "referenceArrayAsIterable")
    }
}
#endif
