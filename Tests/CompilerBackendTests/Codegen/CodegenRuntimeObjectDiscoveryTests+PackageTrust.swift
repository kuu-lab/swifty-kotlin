@testable import CompilerBackend
import Foundation
import Testing

extension CodegenRuntimeObjectDiscoveryTests {
    @Test(arguments: ["Package.swift", "Sources", "Package@swift-6.3.swift"])
    func rejectsGroupWritableRuntimeBuildInputs(relativePath: String) throws {
        let root = try makeFakeRuntimePackageRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let item = root.appendingPathComponent(relativePath)
        if relativePath.hasPrefix("Package@") {
            try FileManager.default.copyItem(at: root.appendingPathComponent("Package.swift"), to: item)
        }
        #expect(CodegenRuntimeSupport.runtimePackageRootRejection(root) == nil)
        let mode = relativePath == "Sources" ? 0o775 : 0o664
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: item.path)
        #expect(CodegenRuntimeSupport.runtimePackageRootRejection(root)?.contains(relativePath) == true)
    }
}
