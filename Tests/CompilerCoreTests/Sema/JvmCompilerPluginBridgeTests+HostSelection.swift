#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JvmCompilerPluginBridgeTests {
    @Test
    func defaultHostComesFromCompilerResources() throws {
        let host = try #require(JvmPluginHostClient.shared.findJvmPluginHostSource(overridePath: nil))
        let expected = try JVMStdlibCatalog.resourceRoot()
            .deletingLastPathComponent()
            .appendingPathComponent("JvmPluginHost.java")
        #expect(URL(fileURLWithPath: host).standardizedFileURL == expected.standardizedFileURL)
        #expect(try String(contentsOf: expected, encoding: .utf8).contains("class JvmPluginHost"))
    }

    @Test
    func explicitHostRequiresAnAbsoluteRegularFile() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let host = directory.appendingPathComponent("JvmPluginHost.java")
        try Data("final class JvmPluginHost {}".utf8).write(to: host)

        let client = JvmPluginHostClient.shared
        #expect(client.findJvmPluginHostSource(overridePath: host.path) == host.path)
        #expect(client.findJvmPluginHostSource(overridePath: directory.path) == nil)
        #expect(client.findJvmPluginHostSource(overridePath: "JvmPluginHost.java") == nil)
        #expect(client.findJvmPluginHostSource(overridePath: directory.appendingPathComponent("missing.java").path) == nil)
    }
}
#endif
