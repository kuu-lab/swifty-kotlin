@testable import CompilerCore
import Foundation
import Testing

extension KlibContainerTests {
    @Test(arguments: [true, false])
    func packedComponentPrefersDefaultOrFirstManifest(includeDefault: Bool) throws {
        var builder = ZipArchiveTests.ZipBuilder()
        builder.addStored("zeta/manifest", "zeta")
        builder.addStored("absent/library", "")
        builder.addStored("beta/library", "")
        builder.addStored("beta/manifest", "beta")
        if includeDefault {
            builder.addStored("default/manifest", "default")
        }
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".klib")
        defer { try? FileManager.default.removeItem(at: path) }
        try Data(builder.build()).write(to: path)

        let container = try KlibContainer(path: path.path)
        let expected = includeDefault ? "default" : "beta"
        #expect(container.component == expected)
        #expect(try String(decoding: container.read("manifest"), as: UTF8.self) == expected)
    }
}
