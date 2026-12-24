#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func inheritedGenericDefaultReferenceAdaptersBoxArguments() throws {
        try repositoryStdlibRuntimeRegression(name: "inheritedGenericDefaultReferenceAdapters")
    }

    @Test
    func inheritedOnlyGenericDefaultReferenceAdaptersKeepDefaultOwner() throws {
        try repositoryStdlibRuntimeRegression(name: "inheritedOnlyGenericDefaultReferenceAdapters")
    }
}

extension JVMBackendTests {
}
#endif
