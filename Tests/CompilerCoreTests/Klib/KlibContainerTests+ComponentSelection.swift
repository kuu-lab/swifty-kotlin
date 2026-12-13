@testable import CompilerCore
import Foundation
import Testing

extension KlibContainerTests {
    @Test(arguments: [true, false])
    func prefersDefaultWithManifest(packed: Bool) throws {
        let entries = (0 ..< 9).map { "candidate\($0)/manifest" } + ["default/manifest"]
        try withSelectionContainer(entries: entries, packed: packed) { path in
            let container = try KlibContainer(path: path)
            #expect(container.component == "default")
        }
    }

    @Test(arguments: [true, false])
    func choosesLeastManifestBearingNameInSwiftStringOrder(packed: Bool) throws {
        let entries = ["e\u{301}/manifest", "z/manifest", "aaa/payload", "default/manifest/"]
        try withSelectionContainer(entries: entries, packed: packed) { path in
            let container = try KlibContainer(path: path)
            #expect(container.component == "z")
        }
    }

    @Test(arguments: [true, false])
    func reportsMissingComponentManifest(packed: Bool) throws {
        try withSelectionContainer(entries: ["manifest", "default/manifest/", "aaa/payload"], packed: packed) { path in
            #expect(throws: KlibFormatError.invalidKlibLayout("no component with a manifest entry")) {
                _ = try KlibContainer(path: path)
            }
        }
    }

    @Test
    func packedCanonicalAliasesKeepTheFirstComponentSpelling() throws {
        let first = "e\u{301}"
        let entries = ["\(first)/payload", "\u{E9}/manifest", "Ω/manifest"]
        try withSelectionContainer(entries: entries, packed: true) { path in
            let container = try KlibContainer(path: path)
            #expect(Array(container.component.utf8) == Array(first.utf8))
            let manifest = try container.manifest()
            #expect(manifest.uniqueName == "selected")
        }
    }

    private func withSelectionContainer(
        entries: [String], packed: Bool, _ body: (String) throws -> Void
    ) throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).klib")
        let contents = "unique_name=selected\nabi_version=2.3.0\nir_signature_versions=1\n"
        defer { try? fm.removeItem(at: root) }

        if packed {
            var archive = ZipArchiveTests.ZipBuilder()
            for entry in entries {
                archive.addStored(entry, contents)
            }
            try Data(archive.build()).write(to: root)
        } else {
            for entry in entries {
                let url = root.appendingPathComponent(entry)
                if entry.hasSuffix("/") {
                    try fm.createDirectory(at: url, withIntermediateDirectories: true)
                } else {
                    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try contents.write(to: url, atomically: true, encoding: .utf8)
                }
            }
        }

        try body(root.path)
    }
}
