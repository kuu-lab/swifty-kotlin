#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func referenceArrayAsListUsesRepositoryStdlib() throws {
        try repositoryStdlibRuntimeRegression(name: "referenceArrayAsList", mode: .jvmJar)
    }

    @Test
    func referenceArrayAsListRunsOfficialKotlinConsumer() throws {
        try officialKotlinRuntimeRegression(name: "referenceArrayAsList")
    }
}
#endif
