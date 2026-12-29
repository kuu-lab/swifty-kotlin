import Foundation
import Testing

@Suite
struct StdlibArtifactFixtureTemporaryRootTests {
    private let environmentKey = "KSWIFTK_TEST_ARTIFACT_TMPDIR"

    @Test
    func explicitPrivateRootOverridesFoundationDefault() throws {
        let root = try makePrivateRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        #expect(try stdlibArtifactFixtureTemporaryRoot(environment: [:])
            == FileManager.default.temporaryDirectory)
        let selected = try stdlibArtifactFixtureTemporaryRoot(environment: [environmentKey: root.path])
        #expect(selected.standardizedFileURL == root.standardizedFileURL)
        #expect(FileManager.default.fileExists(atPath: root.path))
    }

    @Test
    func rejectsInvalidOrNonprivateExplicitRoots() throws {
        let root = try makePrivateRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let file = root.appendingPathComponent("not a directory")
        try Data().write(to: file)
        let publicDirectory = root.appendingPathComponent("nonprivate", isDirectory: true)
        try FileManager.default.createDirectory(
            at: publicDirectory, withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o755]
        )
        let privateDirectory = root.appendingPathComponent("private", isDirectory: true)
        try FileManager.default.createDirectory(
            at: privateDirectory, withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        #expect(try stdlibArtifactFixtureTemporaryRoot(environment: [environmentKey: privateDirectory.path])
            .standardizedFileURL == privateDirectory.standardizedFileURL)
        let link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: privateDirectory)

        for invalid in [
            "", "relative", "/", root.path + "/.", root.path + "/../" + root.lastPathComponent,
            root.appendingPathComponent("missing").path, file.path, publicDirectory.path, link.path,
        ] {
            #expect(throws: (any Error).self, "Unexpectedly accepted: \(invalid)") {
                try stdlibArtifactFixtureTemporaryRoot(environment: [environmentKey: invalid])
            }
        }
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(FileManager.default.fileExists(atPath: publicDirectory.path))
    }

    private func makePrivateRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("artifact root " + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        return root
    }
}
