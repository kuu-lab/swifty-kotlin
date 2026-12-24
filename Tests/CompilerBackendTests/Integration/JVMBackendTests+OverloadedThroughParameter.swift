#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing


extension JVMBackendTests {
    @Test
    func reflectionParameterNamesUseParameterOwner() throws {
        try repositoryStdlibRuntimeRegression(name: "reflectionParameterNames")
    }
}
#endif
