@testable import CompilerBackend
import Foundation
import Testing

extension CodegenRuntimeObjectDiscoveryTests {
    @Test(arguments: [
        "RuntimeCAtomics/include/RuntimeCAtomics.h",
        "RuntimeCAtomics/include/RuntimeCStdio.h",
        "RuntimeCAtomics/RuntimeCAtomics.c",
        "CSQLite/shim.h",
        "CSQLite/module.modulemap",
    ])
    func testRuntimeSourceFingerprintTracksCSources(relativePath: String) throws {
        let fileManager = FileManager.default
        let packageRoot = try makeFakeRuntimePackageRoot()
        defer { try? fileManager.removeItem(at: packageRoot) }
        let scratchRoot = fileManager.temporaryDirectory
            .appendingPathComponent("runtimefp-csources-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: scratchRoot) }

        let file = packageRoot.appendingPathComponent("Sources/" + relativePath)
        try fileManager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "int before(void);".write(to: file, atomically: true, encoding: .utf8)

        let first = try CodegenRuntimeSupport.runtimeSourceFingerprint(
            packageRoot: packageRoot, scratchRoot: scratchRoot
        )

        try "int after_the_edit(void);".write(to: file, atomically: true, encoding: .utf8)
        let edited = try CodegenRuntimeSupport.runtimeSourceFingerprint(
            packageRoot: packageRoot, scratchRoot: scratchRoot
        )
        #expect(edited != first)
    }
}
