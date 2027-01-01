#if canImport(Testing)
import Foundation
@testable import CompilerCore
import Testing

extension BundledStdlibTemplateTests {
    @Test
    func unsignedJVMArrayValueTemplatesKeepSourcePathsAndBytes() throws {
        let directory = try JVMStdlibCatalog.resourceRoot().appendingPathComponent("jvm/kotlin/jvm/internal")
        let sources = try JVMStdlibCatalog.platformImplementationSources(at: directory)
        for (name, size, digest) in [
            ("UByteArrayValue.kt", 2813, "b8d764b159a43781"),
            ("UIntArrayValue.kt", 2796, "8caacb4f88f51f75"),
            ("ULongArrayValue.kt", 2813, "7c11ce79032eca94"),
            ("UShortArrayValue.kt", 2830, "62214907f74f4393"),
        ] {
            let path = directory.appendingPathComponent(name).path
            let bytes = try #require(sources.first { $0.path == path }?.contents)
            #expect(bytes.count == size)
            var hash = StableFNV1a64.Hasher()
            hash.update(bytes: bytes)
            #expect(hash.hexString() == digest)
        }
    }
}
#endif
