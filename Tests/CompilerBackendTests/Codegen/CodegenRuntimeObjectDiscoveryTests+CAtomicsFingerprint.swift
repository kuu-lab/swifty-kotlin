@testable import CompilerBackend
import Foundation
import Testing

extension CodegenRuntimeObjectDiscoveryTests {
    @Test(arguments: ["include/RuntimeCAtomics.h", "include/RuntimeCStdio.h", "RuntimeCAtomics.c"])
    func testRuntimeSourceFingerprintTracksCAtomicsSources(relativePath: String) throws {
        let fileManager = FileManager.default
        let packageRoot = try makeFakeRuntimePackageRoot()
        defer { try? fileManager.removeItem(at: packageRoot) }
        let scratchRoot = fileManager.temporaryDirectory
            .appendingPathComponent("runtimefp-catomics-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: scratchRoot) }

        let file = packageRoot.appendingPathComponent("Sources/RuntimeCAtomics/" + relativePath)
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
